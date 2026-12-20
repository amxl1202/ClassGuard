# 原始工程与整合来源

| 子项目 | 原本地路径 | 原 Git 基线 |
|---|---|---|
| 后端 | `D:/ClassGuard/ClassGuard` | `fe0f8b142497a3288ab1d445ff89f7cfeea7d0fb` / master |
| 鸿蒙 | `D:/dev-eco/ClassGuard` | `9e0a1cf94e3ea9b970e59a49efb827753a168315` / main |
| 需求、协议、数据库、演示素材 | `C:/Users/25161/Desktop/生产实习` | 第 8 组实习交付资料 |
| 正式固件 | 实习资料 `烧录/intelligent_classroom_security` | 本地正式安防模块，未独立纳入 Git |

整合前检查两个 Git 工作区均干净（忽略文件除外）。保留两个原始仓库及各自提交历史，整合工程以清理后的源码快照建立新历史，同时记录来源 commit。原因是原公开仓库历史存在硬编码部署凭据，直接合并会将这类数据带入整合仓库。课程旧版实验、每人提交的副本、个人日报、固件烧录产物和构建缓存仍由原资料目录管理。

原 GitHub 仓库：[后端](https://github.com/amxl1202/harmony-classroom-iot-security)、[鸿蒙 APP](https://github.com/amxl1202/harmony-classroom-iot-security-app)。本次整合在本地完成，发布前核对各模块及演示素材的使用授权。
