package com.example.classguard.service.impl;

import com.example.classguard.constant.CommandType;
import com.example.classguard.dto.CmdContext;
import com.example.classguard.dto.CommandResponse;
import com.example.classguard.entity.Device;
import com.example.classguard.exception.BusinessException;
import com.example.classguard.exception.ErrorCode;
import com.example.classguard.mapper.CommandDispatchMapper;
import com.example.classguard.mapper.DeviceMapper;
import com.example.classguard.service.DeviceService;
import com.example.classguard.service.MqttService;
import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.annotation.Resource;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;

import java.io.IOException;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;

@Slf4j
@Service
public class DeviceServiceImpl implements DeviceService {
    private static final String CLASSROOM_ID = "c101";
    private static final long CMD_RESP_TIMEOUT_MS = 3000L;

    @Resource private DeviceMapper deviceMapper;
    @Resource private CommandDispatchMapper commandDispatchMapper;
    @Resource private MqttService mqttService;
    @Resource private ObjectMapper objectMapper;

    // JVM 内只保存正在进行的 HTTP 等待。用于审计的信息早于发布阶段持久化。
    private final Map<String, CompletableFuture<CommandResponse>> pendingCmds = new ConcurrentHashMap<>();

    // 32 字符，兼容既有 VARCHAR(32) 与固件 cmd_id[40]，不依赖进程内计数。
    private String nextCmdId() {
        return "cmd-" + UUID.randomUUID().toString().replace("-", "").substring(0, 28);
    }

    @Override
    public List<Device> listDevices() {
        return deviceMapper.selectAll();
    }

    @Override
    public CommandResponse sendCommand(String deviceId, String command, Map<String, Object> paras, String issuedBy) {
        CommandType commandType = CommandType.fromCode(command);
        if (commandType == null || deviceId == null || !deviceId.matches("[a-zA-Z0-9_-]{1,32}")) {
            throw new BusinessException(ErrorCode.PARAM_ERROR, "不支持的指令或设备编号");
        }
        Map<String, Object> safeParas = paras == null ? new LinkedHashMap<>() : paras;
        if (commandType.isNeedsValue()) {
            Object value = safeParas.get("value");
            if (!"armed".equals(value) && !"disarmed".equals(value)) {
                throw new BusinessException(ErrorCode.PARAM_ERROR, "set_mode 的 paras.value 须为 armed 或 disarmed");
            }
        }
        String cmdId = nextCmdId();
        Map<String, Object> envelope = new LinkedHashMap<>();
        envelope.put("v", 1);
        envelope.put("classroom_id", CLASSROOM_ID);
        envelope.put("device_id", deviceId);
        envelope.put("msg_type", "cmd");
        envelope.put("cmd_id", cmdId);
        envelope.put("issued_by", issuedBy);
        envelope.put("command", command);
        envelope.put("paras", safeParas);
        String payload;
        try {
            payload = objectMapper.writeValueAsString(envelope);
        } catch (IOException e) {
            throw new BusinessException(ErrorCode.INTERNAL_ERROR, "指令序列化失败");
        }

        commandDispatchMapper.insert(new CmdContext(cmdId, CLASSROOM_ID, deviceId, command, issuedBy));
        CompletableFuture<CommandResponse> future = new CompletableFuture<>();
        pendingCmds.put(cmdId, future);
        try {
            try {
                mqttService.publish("classroom/" + CLASSROOM_ID + "/device/" + deviceId + "/cmd", payload, 1);
            } catch (Exception e) {
                // 发布失败不一定代表设备没收到，保留持久化上下文供迟到回执匹配。
                log.warn("指令发布未确认：cmdId={}", cmdId, e);
                throw timeout(cmdId);
            }
            return future.get(CMD_RESP_TIMEOUT_MS, TimeUnit.MILLISECONDS);
        } catch (TimeoutException e) {
            log.warn("等待设备回执超时：cmdId={}", cmdId);
            throw timeout(cmdId);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            throw new BusinessException(ErrorCode.INTERNAL_ERROR);
        } catch (ExecutionException e) {
            log.error("设备回执处理异常：cmdId={}", cmdId, e);
            throw new BusinessException(ErrorCode.INTERNAL_ERROR);
        } finally {
            pendingCmds.remove(cmdId, future);
        }
    }

    private BusinessException timeout(String cmdId) {
        CommandResponse response = new CommandResponse();
        response.setCmdId(cmdId);
        return new BusinessException(ErrorCode.DEVICE_CMD_TIMEOUT, response);
    }

    @Override
    public void completeCommand(String cmdId, CommandResponse response) {
        CompletableFuture<CommandResponse> future = pendingCmds.get(cmdId);
        if (future != null) {
            future.complete(response);
        }
    }

    @Override
    public void updateOnlineStatus(String classroomId, String deviceId, boolean online) {
        Device device = new Device();
        device.setClassroomId(classroomId);
        device.setDeviceId(deviceId);
        device.setDeviceName("");
        device.setOnline(online ? 1 : 0);
        deviceMapper.upsert(device);
    }

    @Override
    public CmdContext getCmdContext(String cmdId) {
        return commandDispatchMapper.findPending(cmdId);
    }

    @Override
    public void removeCmdContext(String cmdId) {
        commandDispatchMapper.markCompleted(cmdId);
    }
}
