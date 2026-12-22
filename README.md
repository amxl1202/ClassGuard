# ClassGuard 智能教室安防系统

ClassGuard 面向校园教室安全管理，包含鸿蒙移动端、Java 后端、EMQX MQTT 消息服务及 RK2206 设备端。通过传感数据上报、本地告警联动、远程控制与执行历史，实现感知、告警、处置、追溯。

本版本为第 8 组生产实习项目的工程化整合版本（V0.6）。

![系统架构](assets/architecture/图2-1_系统总体架构示意.png)

## 功能概览

- 安防监测：人体红外、门磁、烟雾、设备在线状态与告警历史。
- 远程控制：门禁、声光、通风和布撤防，支持指令回执及执行记录。
- 用户管理：JWT 登录、角色权限和邀请码注册。
- 无硬件演示：使用虚拟设备连接真实 EMQX 与 Java 后端，验证完整软件链路。

## 技术栈

- 后端：Java 17、Spring Boot 3.0.2、MyBatis、MySQL 8、JUnit 5、Mockito、JWT、BCrypt。
- 通信：EMQX 5.3.2、Eclipse Paho、MQTT 3.1.1、MQTT over WebSocket、REST。
- 客户端：HarmonyOS、ArkTS、ArkUI，轻量 WebSocket/MQTT 客户端及本地会话管理。
- 固件：RK2206、OpenHarmony LiteOS-M、C、传感器采集、执行器控制、LCD。

## 工程目录

| 目录 | 内容 |
|---|---|
| [`backend`](backend/README.md) | Spring Boot 应用、单元测试、Dockerfile |
| [`harmony-app`](harmony-app/README.md) | DevEco Studio 独立工程 |
| [`firmware`](firmware/README.md) | 正式安防固件模块、LCD 字库 |
| [`database`](database) | V0.6 初始化脚本和 V0.5/V0.6 升级 SQL |
| [`deploy`](deploy/README.md) | Docker Compose 运行配置、EMQX ACL、随机凭据生成 |
| [`tools`](tools/README.md) | MQTT 遥测与远程控制模拟器 |
| [`docs`](docs/README.md) | 接口规范、历史设计基线、验证记录 |
| [`assets`](assets) | 原项目架构图与功能演示截图 |

## 快速运行模拟演示

安装 Docker Engine / Docker Desktop、Docker Compose、Python 3 和 Node.js。从本工程根目录执行：

```powershell
python deploy/prepare.py
docker compose up --build -d
docker compose ps
docker compose logs -f backend
```

首次启动生成 `.env` 和 `deploy/generated/`，其中包含本地随机口令。后端、数据库和 Broker 使用独立账户，端口默认只绑定本机。初次创建的后台管理员用户名为 `admin`，密码保存在本地 `.env` 的 `CLASSROOM_ADMIN_PASSWORD`。

后端日志出现启动自检全部通过后，在另一终端运行：

```powershell
python tools/run_demo.py device 30
python tools/run_demo.py full 45
```

两个模拟器均使用 `c101/dev-01`，依次运行。`device` 展示烟雾和告警；`full` 通过 REST 下发指令、由虚拟设备返回 MQTT 回执并记录执行历史。

### 本机 Java 备用启动方式

如果 Java 基础镜像下载受限，已验证的备用方式为 Docker 运行 MySQL 和 EMQX，本机运行后端。需安装 JDK 17 或以上及 Maven。

```powershell
python deploy/prepare.py
docker compose -f compose.yaml -f compose.native.yaml up -d mysql emqx
cd backend
mvn -B clean verify
cd ..
python deploy/run_backend.py
```

另开终端运行模拟器。局域网访问及数据库迁移详见 [部署指南](deploy/README.md)。

## 关键实现

### 远程控制

```mermaid
sequenceDiagram
    participant App as 鸿蒙 APP
    participant API as 后端
    participant DB as MySQL
    participant Broker as EMQX
    participant Dev as RK2206/模拟端
    App->>API: REST 控制请求、JWT
    API->>DB: 持久化 cmd_id 与下发上下文
    API->>API: 注册 CompletableFuture
    API->>Broker: QoS1 cmd
    Broker->>Dev: 控制指令
    Dev->>Broker: QoS1 cmd_resp
    Broker->>API: 回执
    API->>DB: 幂等写执行记录、标记上下文完成
    API-->>App: 回执及真实执行器状态
```

如果超过 3 秒未收到回执，API 返回 3002 与 cmdId；此后收到合法回执仍可依据数据库上下文补录。设备状态和回执来源与 MQTT 主题核验一致。关键 QoS1 消息完成业务处理后才确认；后端使用持久会话尝试接收重投及离线积压。

## 软件验证

```powershell
cd backend
mvn -B verify
```

本工程的模拟器仅用于验证协议与软件链路，真机需另行提供 RK2206 SDK、实际硬件模块、编译烧录及验收。详见 [测试资料](docs/testing/verification.md)。

## 项目来源与协作

原后端与鸿蒙仓库分别为 [Java 后端](https://github.com/amxl1202/harmony-classroom-iot-security) 和 [鸿蒙 APP](https://github.com/amxl1202/harmony-classroom-iot-security-app)。本整合版基于本机工程与第 8 组资料，保留原始仓库作为历史来源。源代码贡献归原项目成员与相关权利人，设备驱动保留原 Apache 2.0 声明，生成的 Noto Sans SC 字库附有 OFL 许可。公开前需核实团队代码与交付素材的发布授权。

当前支持单教室单设备演示，业务接口保持原约定。多设备接入、硬件完整性、跨实例路由、Broker 崩溃恢复、TLS 与长期负载仍需针对正式部署补充验证。
