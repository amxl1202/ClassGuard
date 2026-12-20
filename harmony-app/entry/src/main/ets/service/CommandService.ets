import { StorageKeys } from '../common/Constants';
import { ErrorCode } from '../common/ErrorCode';
import { ActuatorsState, CmdParas, CommandResult, CommandState } from '../model/Models';
import { DeviceApi } from './DeviceApi';

/**
 * 设备指令统一入口。
 *
 * <p>职责：APP 侧所有对设备的控制动作（门禁、消音、告警灯、通风、布防/撤防）都必须经过本类，
 * 由本类调用后端 API-09（POST /api/devices/{deviceId}/command），
 * 再由后端校验 JWT/role 后以 backend 账号发布 MQTT cmd。
 *
 * <p>为什么不能让页面直接发 MQTT：《MQTT接口文档 v1.2》§8「APP 不直接发布 MQTT 指令」、
 * §12「app 账号仅订阅、无发布权限」——权限校验收敛在后端，APP 直发等于绕过鉴权。
 *
 * <p>状态刷新策略：以 cm_resp 回执中的 state 为准覆盖本地执行器状态（后到覆盖，MQTT v1.2 §4），
 * 不采用「点击即改本地状态」的乐观更新——设备离线时那样会显示假的执行成功。
 */
export class CommandService {

    /**
     * 下发一条设备指令并同步等待结果（后端最多等 3 秒）。
     *
     * @param deviceId 设备编号（本期 dev-01，取自 MqttConfig.DEVICE_ID）
     * @param command  指令名，取值见《MQTT接口文档 v1.2》§8
     * @param paras    指令参数；set_mode 传 { value: 'armed' | 'disarmed' }，其余传空对象
     * @returns 后端返回的指令执行结果（含 cmdId / result / reason / state）
     * @throws ApiError 3002 设备未响应、2003 无权限、5000 内部错误等，均由后端统一返回
     */
    static async execute(deviceId: string, command: string, paras: CmdParas): Promise<CommandResult> {
        // 走 REST API-09：后端生成 cmd_id、以 backend 账号发布 QoS1 cmd，并等待 cmd_resp
        const resp: CommandResult = await DeviceApi.sendCommand(deviceId, command, paras);
        // 用回执快照覆盖本地执行器状态，保证界面与硬件一致（避免乐观更新造成假成功）
        CommandService.applyState(resp.state);
        return resp;
    }

    /**
     * 把 cmd_resp.state（snake_case）写入 AppStorage 的执行器状态（camelCase）。
     * state 为 null（如 3002 超时响应）时不做任何覆盖，界面保持上一次已知状态。
     *
     * @param state 设备回执中的执行器状态快照，可为 null
     */
    static applyState(state: CommandState | null): void {
        if (state === null) {
            return;
        }
        const next: ActuatorsState = new ActuatorsState();
        if (state.door_lock !== undefined) {
            next.doorLock = state.door_lock;
        }
        if (state.buzzer !== undefined) {
            next.buzzer = state.buzzer;
        }
        if (state.alarm_light !== undefined) {
            next.alarmLight = state.alarm_light;
        }
        if (state.ventilation !== undefined) {
            next.ventilation = state.ventilation;
        }
        AppStorage.setOrCreate(StorageKeys.ACTUATORS, next);
    }

    /**
     * 把指令执行结果转成给用户看的提示文案。
     * fail/ignored 时优先展示设备原因码的中文解释（E01 不支持的命令、I01 当前无进行中告警等）。
     *
     * @param resp 后端返回的指令执行结果
     * @returns 可直接用于 toast 的文案
     */
    static resultText(resp: CommandResult): string {
        if (resp.result === 'success') {
            return '执行成功';
        }
        const reason: string = ErrorCode.deviceReason(resp.reason);
        if (resp.result === 'ignored') {
            return reason !== '' ? '已忽略：' + reason : '设备已忽略该指令';
        }
        if (resp.result === 'fail') {
            return reason !== '' ? '执行失败：' + reason : '执行失败';
        }
        return reason !== '' ? reason : '执行结果未知';
    }
}
