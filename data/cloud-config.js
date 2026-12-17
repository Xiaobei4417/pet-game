// V0.49 云端账号配置（支持中国大陆直连：uniCloud 阿里云免费空间 / 腾讯云开发 CloudBase / 阿里云 FC / 自建 Node）
// 将部署好的单入口 HTTPS URL 填入 endpoint 即可让全服玩家平滑升级为云端账号，无需修改游戏代码！
window.PET_CLOUD_CONFIG = {
  // 留空字符串 '' 时自动运行在「本地存储 + PG49 存档码」模式；
  // 填入国内云函数 URL（如 'https://fc-mp-xxxx.next.bspapp.com/pet-account-api'）后自动启用云端同步。
  endpoint: '',
  // 可选标识：'unicloud' | 'cloudbase' | 'custom'
  provider: 'unicloud',
  // 请求超时（毫秒），针对中国大陆移动网络优化
  timeoutMs: 8000,
  // 是否允许玩家在账号中心手动填写/测试自定义云端接口（方便开发联调与私有服）
  allowCustomEndpoint: true
};
