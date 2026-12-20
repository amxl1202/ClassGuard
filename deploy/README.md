# 部署指南

## 新建独立 Docker 环境

从仓库根目录执行 `python deploy/prepare.py`，生成 `.env` 与 `deploy/generated`。再运行 `docker compose up --build -d`。随机密码不会打印到日志。Docker Compose 创建独立 MySQL 与 EMQX 数据卷。

数据库脚本初始化业务库和 MQTT 认证库。MySQL 业务账号仅有业务库 SELECT/INSERT/UPDATE 权限；EMQX 认证账号只能读取独立 MQTT 认证表。Broker 账号采用随机密码与加盐 SHA-256；`acl.conf` 将 backend、app、dev-01 的发布订阅权限限制为各自所需的主题。MQTT 认证和 ACL 方法来自 [EMQX MySQL 认证配置](https://docs.emqx.com/en/emqx/latest/guides/access-control/authn/mysql.html) 与 [EMQX ACL 文件规则](https://docs.emqx.com/en/emqx/latest/release-notes/auth-4.4-to-5.1-compatibility.html)。

端口为 8080（REST）、11883（MQTT TCP，容器内 1883）、8083（MQTT WebSocket）。默认只绑定 `127.0.0.1`。连接局域网真机时，修改 `.env` 中 `CLASSGUARD_BIND_ADDRESS` 为服务器可访问的局域网 IP，再执行 `docker compose up -d`。APP 和固件本地配置须填同一地址及实际端口。本环境明文 HTTP/MQTT/WS 面向受控局域网联调。

使用 `docker compose logs backend emqx` 查看启动状态。停止新环境时使用 `docker compose down`，默认保留数据库数据卷。已有卷不自动重跑初始化 SQL。勿删除原实习数据库或使用原数据卷；需要升级时先备份。

## Java 镜像下载受限时的本机后端方式

本次本机 Docker 镜像代理返回了 Maven/Temurin 基础镜像 401，已使用实际 MySQL、EMQX 容器及本机构建 JAR 完成联调。可采用此路径（不需要 Java 容器镜像）：

```powershell
python deploy/prepare.py  # 首次，没有 .env 时执行
docker compose -f compose.yaml -f compose.native.yaml up -d mysql emqx
cd backend
mvn -B clean verify
cd ..
python deploy/run_backend.py
```

另开终端执行 `python tools/run_demo.py full 45` 或安装 Paho 后执行 `python tools/integration_smoke.py`。本机方案仅额外在 127.0.0.1 映射 MySQL（默认 13306）；与全容器方式选择其一运行，避免端口冲突。

## 已有 MySQL 数据库升级

- V0.4 先执行 `database/migrations/upgrade_v0.5_alarm_dedup.sql`（告警联合索引）。
- V0.5 执行 `database/migrations/upgrade_v0.6_dispatch.sql`（持久化指令上下文、教室设备范围去重）。
- 全新数据库直接执行 `database/classroom_security_init.sql`，无需重复迁移。

手工部署时使用 root 或数据库管理员按 `database/classroom_security_user.sql` 注释创建业务账号，并显式配置 MQTT 用户与 ACL。使用 Docker 生成的数据库初始化文件适用于独立新环境，不应在历史业务数据库直接执行。

## 凭据说明

项目首次生成新环境使用随机密钥，不把真实账号密码写入源码。重新生成凭据会影响已有 MySQL、EMQX 与账户数据；必须在各服务内按实际保存的账号同步轮换，不能只改 `.env`。旧 GitHub 仓库的历史公开凭据须由原有服务器管理者更换，并清理历史后再发布。
