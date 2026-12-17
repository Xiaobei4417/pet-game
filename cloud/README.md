# 宠物对战消消乐 V0.49 — 中国大陆云端账号平滑升级指南

V0.49 已内置 **双层混合云端架构（`HybridCloudAdapter`）**：
- **本地优先缓存**：离线/弱网下 0ms 秒开，战斗奖励立刻入账，有网时自动补推云端队列。
- **中国大陆直连**：摒弃在大陆容易抽风/被墙的 Firebase / Supabase / `.workers.dev`，采用 **单入口 HTTPS JSON 协议**，无需邮箱验证、无需翻墙，直接用 **账号昵称 + 密码** 跨手机实时同步金币、钻石、战绩、签到与出战阵容。

---

## 推荐方案 A：DCloud uniCloud（阿里云中国大陆免费版，5 分钟零费用上线）

1. 打开 [uniCloud 控制台](https://unicloud.dcloud.net.cn/)，注册并创建一个 **阿里云** 免费服务空间。
2. 在「云数据库」中新建表：`pet_accounts`。
3. 在「云函数」中新建函数 `pet-account-api`，将本项目 `cloud/unicloud-account-api/index.js` 全部内容粘贴进去并部署。
4. 进入该函数详情页，开启 **「云函数 URL 化」**，路径填写 `/pet-account-api`，复制生成的 HTTPS 完整地址（如 `https://fc-mp-xxxx.next.bspapp.com/pet-account-api`）。
5. 打开本项目 `data/cloud-config.js`，将该地址填入 `endpoint` 字段，提交到 GitHub Pages 即可让所有玩家自动升级云端账号！

> 💡 开发测试期间，也可以直接打开游戏左上角 **头像 → 训练家账号中心 → ☁️ 云端接入**，直接粘贴该 HTTPS 地址并点击「测试连通并启用」，立刻实时生效。

---

## 推荐方案 B：腾讯云开发 CloudBase（微信/国内移动网络极速直连）

1. 打开腾讯云开发控制台，创建环境并新建集合 `pet_accounts`。
2. 创建云函数 `pet-account-api`，上传 `cloud/cloudbase-account-api/index.js`（依赖 `@cloudbase/node-sdk`）。
3. 开启「HTTP 访问服务」并绑定 `/pet-account-api`，将得到的 HTTPS URL 填入 `data/cloud-config.js` 即可。

---

## 通用单入口 REST 协议（方便接入任何自建国内服务器）

所有请求均发往同一个 `endpoint` URL（`POST`，`Content-Type: application/json`）：

| `action` | 请求参数 | 返回格式 |
|---|---|---|
| `health` | `{ action: "health" }` | `{ ok: true, provider, serverTime }` |
| `register` | `{ action: "register", username, passwordHash, profile }` | `{ ok: true, token, profile }` |
| `login` | `{ action: "login", username, passwordHash }` | `{ ok: true, token, profile }` |
| `sync` | `{ action: "sync", token, profile }` | `{ ok: true, profile }` |
| `leaderboard` | `{ action: "leaderboard" }` | `{ ok: true, list: [{ nickname, wins, coins }] }` |
