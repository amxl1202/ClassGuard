package com.example.classguard.service.impl;

import com.example.classguard.dto.CmdContext;
import com.example.classguard.dto.CommandResponse;
import com.example.classguard.entity.DeviceRecord;
import com.example.classguard.exception.BusinessException;
import com.example.classguard.mapper.CommandDispatchMapper;
import com.example.classguard.mapper.DeviceMapper;
import com.example.classguard.service.AlarmService;
import com.example.classguard.service.DeviceService;
import com.example.classguard.service.MqttService;
import com.example.classguard.service.RecordService;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.mockito.InOrder;
import org.springframework.test.util.ReflectionTestUtils;

import java.util.Map;
import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;

class CommandFlowTest {
    private final ObjectMapper objectMapper = new ObjectMapper();
    private final CommandDispatchMapper dispatchMapper = mock(CommandDispatchMapper.class);
    private final MqttService mqttService = mock(MqttService.class);
    private final RecordService records = mock(RecordService.class);
    private final AlarmService alarms = mock(AlarmService.class);

    private DeviceServiceImpl service() {
        DeviceServiceImpl service = new DeviceServiceImpl();
        ReflectionTestUtils.setField(service, "commandDispatchMapper", dispatchMapper);
        ReflectionTestUtils.setField(service, "mqttService", mqttService);
        ReflectionTestUtils.setField(service, "deviceMapper", mock(DeviceMapper.class));
        ReflectionTestUtils.setField(service, "objectMapper", objectMapper);
        return service;
    }

    private MqttMessageProcessor processor(DeviceService service) {
        MqttMessageProcessor processor = new MqttMessageProcessor();
        ReflectionTestUtils.setField(processor, "deviceService", service);
        ReflectionTestUtils.setField(processor, "alarmService", alarms);
        ReflectionTestUtils.setField(processor, "recordService", records);
        ReflectionTestUtils.setField(processor, "objectMapper", objectMapper);
        return processor;
    }

    private String receipt(String deviceId, String cmdId, String result) {
        return "{\"v\":1,\"classroom_id\":\"c101\",\"device_id\":\"" + deviceId +
                "\",\"msg_type\":\"cmd_resp\",\"cmd_id\":\"" + cmdId + "\",\"result\":\"" + result + "\"}";
    }

    @Test
    void insertBeforePublishAndFastReceiptAcrossNewInstances() throws Exception {
        for (int i = 0; i < 2; i++) {
            DeviceServiceImpl service = service();
            doAnswer(call -> {
                String cmdId = objectMapper.readTree((String) call.getArgument(1)).get("cmd_id").asText();
                CommandResponse response = new CommandResponse();
                response.setCmdId(cmdId);
                response.setResult("success");
                service.completeCommand(cmdId, response);
                return null;
            }).when(mqttService).publish(anyString(), anyString(), eq(1));
            assertEquals("success", service.sendCommand("dev-01", "door_lock", Map.of(), "admin").getResult());
        }
        ArgumentCaptor<CmdContext> contexts = ArgumentCaptor.forClass(CmdContext.class);
        InOrder order = inOrder(dispatchMapper, mqttService);
        order.verify(dispatchMapper).insert(contexts.capture());
        order.verify(mqttService).publish(anyString(), anyString(), eq(1));
        order.verify(dispatchMapper).insert(contexts.capture());
        order.verify(mqttService).publish(anyString(), anyString(), eq(1));
        String first = contexts.getAllValues().get(0).getCmdId();
        String second = contexts.getAllValues().get(1).getCmdId();
        assertNotEquals(first, second);
        assertTrue(first.matches("cmd-[0-9a-f]{28}"));
    }

    @Test
    void timeoutAndPublishFailureKeepDurableContext() throws Exception {
        doThrow(new IllegalStateException("offline")).when(mqttService).publish(anyString(), anyString(), eq(1));
        var failure = assertThrows(BusinessException.class,
                () -> service().sendCommand("dev-01", "door_lock", Map.of(), "admin"));
        assertEquals(3002, failure.getCode());
        CmdContext stored = captureDispatch();
        assertEquals(stored.getCmdId(), ((CommandResponse) failure.getData()).getCmdId());
        verify(dispatchMapper, never()).markCompleted(anyString());
    }

    private CmdContext captureDispatch() {
        ArgumentCaptor<CmdContext> context = ArgumentCaptor.forClass(CmdContext.class);
        verify(dispatchMapper).insert(context.capture());
        return context.getValue();
    }

    @Test
    void lateReceiptAfterRestartUsesPersistedContext() {
        DeviceServiceImpl freshService = service();
        when(dispatchMapper.findPending("cmd-id")).thenReturn(new CmdContext("cmd-id", "c101", "dev-01", "door_lock", "admin"));
        processor(freshService).onMessage("classroom/c101/device/dev-01/cmd_resp", receipt("dev-01", "cmd-id", "success"));
        ArgumentCaptor<DeviceRecord> record = ArgumentCaptor.forClass(DeviceRecord.class);
        InOrder order = inOrder(records, dispatchMapper);
        order.verify(records).saveFromMqtt(record.capture());
        order.verify(dispatchMapper).markCompleted("cmd-id");
        assertEquals("admin", record.getValue().getIssuedBy());
        assertEquals("door_lock", record.getValue().getCommand());
    }

    @Test
    void mismatchedTopicAndDeviceCannotCompleteCommand() {
        DeviceService service = mock(DeviceService.class);
        when(service.getCmdContext("cmd-id")).thenReturn(new CmdContext("cmd-id", "c101", "dev-01", "door_lock", "admin"));
        MqttMessageProcessor processor = processor(service);
        processor.onMessage("classroom/c101/device/dev-01/cmd_resp", receipt("dev-02", "cmd-id", "success"));
        processor.onMessage("classroom/c101/device/dev-02/cmd_resp", receipt("dev-02", "cmd-id", "success"));
        processor.onMessage("classroom/c101/device/dev-01/cmd_resp", receipt("dev-01", "cmd-id", "fake"));
        verifyNoInteractions(records);
        verify(service, never()).completeCommand(anyString(), any());
    }

    @Test
    void recordCommittedBeforeWakeAndDatabaseFailureBlocksWake() {
        DeviceService service = mock(DeviceService.class);
        when(service.getCmdContext("cmd-id")).thenReturn(new CmdContext("cmd-id", "c101", "dev-01", "door_lock", "admin"));
        MqttMessageProcessor processor = processor(service);
        String topic = "classroom/c101/device/dev-01/cmd_resp";
        String payload = receipt("dev-01", "cmd-id", "success");
        doThrow(new IllegalStateException("db unavailable")).doNothing().when(records).saveFromMqtt(any());
        assertThrows(IllegalStateException.class, () -> processor.onMessage(topic,payload));
        verify(service, never()).completeCommand(anyString(),any());
        verify(service, never()).removeCmdContext(anyString());
        processor.onMessage(topic,payload);
        InOrder order = inOrder(records, service);
        order.verify(records, times(2)).saveFromMqtt(any());
        order.verify(service).removeCmdContext("cmd-id");
        order.verify(service).completeCommand(eq("cmd-id"),any());
    }

    @Test
    void processedOrUnknownReceiptDoesNotInsertAgain() {
        DeviceService service = mock(DeviceService.class);
        processor(service).onMessage("classroom/c101/device/dev-01/cmd_resp", receipt("dev-01", "cmd-id", "success"));
        verifyNoInteractions(records);
        verify(service, never()).completeCommand(anyString(),any());
    }
}
