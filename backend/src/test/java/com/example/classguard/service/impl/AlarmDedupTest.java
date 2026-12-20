package com.example.classguard.service.impl;

import com.example.classguard.entity.Alarm;
import com.example.classguard.mapper.AlarmMapper;
import org.junit.jupiter.api.Test;
import org.springframework.test.util.ReflectionTestUtils;
import static org.mockito.Mockito.*;

class AlarmDedupTest {
    @Test
    void repeatedIdIsScopedToClassroomAndDevice() {
        AlarmMapper mapper = mock(AlarmMapper.class);
        AlarmServiceImpl service = new AlarmServiceImpl();
        ReflectionTestUtils.setField(service, "alarmMapper", mapper);
        Alarm a = new Alarm(); a.setClassroomId("c101"); a.setDeviceId("dev-01"); a.setAlarmId("alarm-1");
        Alarm b = new Alarm(); b.setClassroomId("c101"); b.setDeviceId("dev-02"); b.setAlarmId("alarm-1");
        when(mapper.selectRecentByAlarmId("c101", "dev-01", "alarm-1",10)).thenReturn(a);
        service.saveFromMqtt(a);
        service.saveFromMqtt(b);
        verify(mapper, never()).insert(a);
        verify(mapper).insert(b);
    }
}
