package com.example.classguard.service.impl;

import com.example.classguard.config.MqttConfig;
import com.example.classguard.service.MqttMessageListener;
import com.example.classguard.service.MqttService;
import jakarta.annotation.PreDestroy;
import jakarta.annotation.Resource;
import lombok.extern.slf4j.Slf4j;
import org.eclipse.paho.client.mqttv3.IMqttDeliveryToken;
import org.eclipse.paho.client.mqttv3.MqttCallbackExtended;
import org.eclipse.paho.client.mqttv3.MqttClient;
import org.eclipse.paho.client.mqttv3.MqttConnectOptions;
import org.eclipse.paho.client.mqttv3.MqttException;
import org.eclipse.paho.client.mqttv3.MqttMessage;
import org.eclipse.paho.client.mqttv3.persist.MemoryPersistence;
import org.springframework.stereotype.Service;

import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.concurrent.CopyOnWriteArrayList;

/**
 * MQTT 订阅模块实现（设计说明书 §4.4 / MQTT 接口文档 v1.2）。
 * <p>以 backend 账号、ClientID backend-service 连接 EMQX，订阅 classroom/+/device/+/# 全部上行主题
 * （MQTT 接口文档 v1.2 §3）。本模块<strong>只负责连接/订阅/发布</strong>与 Paho 回调适配，
 * 业务分发经 {@link MqttMessageListener} 解耦（上行消息由启动流程注册的
 * MqttMessageProcessor 消费），自身不依赖任何业务服务，避免循环依赖。
 *
 * <p>连接约定（MQTT 接口文档 v1.2 §2）：KeepAlive 60s、持久会话、断线自动重连。关键上行消息写库后才返回回调。
 */
@Slf4j
@Service
public class MqttServiceImpl implements MqttService {

    /** 后端通配订阅全部上行主题（data/status/alarm/cmd_resp，MQTT 接口文档 v1.2 §3） */
    private static final String[] SUBSCRIBE_TOPICS = {
            "classroom/+/device/+/data", "classroom/+/device/+/status",
            "classroom/+/device/+/alarm", "classroom/+/device/+/cmd_resp"
    };
    private static final int[] SUBSCRIBE_QOS = {0, 1, 1, 1};

    /** MQTT 连接参数（application.properties 的 mqtt.*，松弛绑定到 MqttConfig） */
    @Resource
    private MqttConfig mqttConfig;

    /** 上行消息监听器（StartupCheckRunner 启动时注册 MqttMessageProcessor；写少读多，CopyOnWriteArrayList 保证遍历安全） */
    private final List<MqttMessageListener> listeners = new CopyOnWriteArrayList<>();

    /** Paho 客户端（volatile：连接/重连线程与业务发布线程间的可见性） */
    private volatile MqttClient client;

    @Override
    public void registerListener(MqttMessageListener listener) {
        listeners.add(listener);
    }

    @Override
    public void connectAndSubscribe() {
        // ① 幂等保护：已连接则直接返回，允许重复调用而不重建连接
        if (client != null && client.isConnected()) {
            log.info("MQTT 已连接（broker={}），跳过重复连接", mqttConfig.getBroker());
            return;
        }

        try {
            // ② 创建 Paho 客户端，Broker 会话采用稳定 ClientID。
            MqttClient newClient = new MqttClient(mqttConfig.getBroker(), mqttConfig.getClientId(), new MemoryPersistence());
            newClient.setTimeToWait(3000);

            // ③ 连接参数（MQTT 接口文档 v1.2 §2）
            MqttConnectOptions options = new MqttConnectOptions();
            options.setUserName(mqttConfig.getUsername());
            options.setPassword(mqttConfig.getPassword().toCharArray());
            // KeepAlive 60s（MQTT v1.2 §2）
            options.setKeepAliveInterval(60);
            // Broker 保留后端订阅及支持的 QoS1 离线消息。
            options.setCleanSession(false);
            // 断线自动重连（设计说明书 §4.4）
            options.setAutomaticReconnect(true);

            // ④ 回调设置：使用 MqttCallbackExtended 以获得 connectComplete（含重连完成）
            newClient.setCallback(new MqttCallbackExtended() {

                @Override
                public void connectComplete(boolean reconnect, String serverURI) {
                    log.info("MQTT 连接完成（reconnect={}, serverURI={}）", reconnect, serverURI);
                    // 每次连接确认订阅，首次建立会话和重连均适用。
                    try {
                        // 此处引用本次连接创建的客户端实例（回调时序可能早于字段赋值，避免空引用）
                        newClient.subscribe(SUBSCRIBE_TOPICS, SUBSCRIBE_QOS);
                        log.info("订阅成功（QoS1）：topic={}", String.join(",", SUBSCRIBE_TOPICS));
                    } catch (MqttException e) {
                        log.error("MQTT 订阅失败：topic={}", String.join(",", SUBSCRIBE_TOPICS), e);
                    }
                }

                @Override
                public void connectionLost(Throwable cause) {
                    // setAutomaticReconnect(true) 已启用，Paho 将自动重连，无需人工干预
                    log.warn("MQTT 连接断开，自动重连中：{}", (cause == null ? "未知原因" : cause.getMessage()));
                }

                @Override
                public void messageArrived(String topic, MqttMessage message) {
                    // Paho 在 messageArrived 正常返回后确认 QoS1。如果数据库写入失败，异常
                    // 向上传播，由 Paho 断开并在持久会话重连时接收重投，避免提前确认后丢失关键消息。
                    String payload = new String(message.getPayload(), StandardCharsets.UTF_8);
                    dispatch(topic, payload);
                }

                @Override
                public void deliveryComplete(IMqttDeliveryToken token) {
                    // 空实现：后端仅发布 cmd（QoS1），QoS1 由 Paho 内部完成确认，无需业务处理
                }
            });

            // ⑤ 建立连接，成功后再赋值字段，保证业务看到的 client 一定可用
            newClient.connect(options);
            this.client = newClient;
            // 首次连接时 connectComplete 回调时序不保证早于本方法返回，
            // 此处同步再订阅一次作为启动自检确认；重复订阅同一主题无副作用
            this.client.subscribe(SUBSCRIBE_TOPICS, SUBSCRIBE_QOS);
            log.info("订阅成功（QoS1）：topic={}", String.join(",", SUBSCRIBE_TOPICS));
        } catch (MqttException e) {
            // 启动自检失败：复位客户端状态并抛出，由 StartupCheckRunner 终止启动
            this.client = null;
            throw new IllegalStateException("MQTT 连接/订阅失败：broker=" + mqttConfig.getBroker(), e);
        }
    }

    @Override
    public void publish(String topic, String payload, int qos) {
        // 未连接即链路不可用：sendCommand 捕获该异常后转为 3002 设备未响应
        if (client == null || !client.isConnected()) {
            throw new IllegalStateException("MQTT 未连接，无法发布");
        }
        try {
            MqttMessage message = new MqttMessage(payload.getBytes(StandardCharsets.UTF_8));
            message.setQos(qos);
            client.publish(topic, message);
            log.debug("MQTT 发布成功：topic={}, qos={}, payload={}", topic, qos, payload);
        } catch (MqttException e) {
            log.error("MQTT 发布失败：topic={}, payload={}", topic, payload, e);
            throw new IllegalStateException("MQTT 发布失败", e);
        }
    }

    /** 单线程按到达顺序处理；数据库异常传播给 Paho，避免错误确认。 */
    private void dispatch(String topic, String payload) {
        for (MqttMessageListener listener : listeners) {
            listener.onMessage(topic, payload);
        }
    }

    /**
     * 断开连接并释放资源。
     * <p>@PreDestroy：应用关闭时由 Spring 容器回调（优雅停机），确保 MQTT 正常离线，
     * 避免 broker 等待 KeepAlive 超时才判定后端离线。
     */
    @Override
    @PreDestroy
    public void disconnect() {
        if (client != null && client.isConnected()) {
            try {
                client.disconnect();
                client.close();
                log.info("MQTT 已断开连接并释放客户端资源");
            } catch (MqttException e) {
                log.error("MQTT 断开连接异常（停机阶段忽略）", e);
            }
        }
        client = null;

    }
}
