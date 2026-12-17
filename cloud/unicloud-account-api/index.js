'use strict';
/**
 * 宠物对战消消乐 V0.49 — DCloud uniCloud（阿里云中国大陆节点免费空间）账号云函数
 * 部署方式：
 *   1. 在 https://unicloud.dcloud.net.cn 创建「阿里云」免费服务空间（国内直连，免翻墙）
 *   2. 新建数据表：pet_accounts（无需额外建字段，自动 schemaless）
 *   3. 新建云函数 pet-account-api，粘贴本文件并上传部署
 *   4. 在云函数详情页开启「云函数 URL 化」，路径填 /pet-account-api
 *   5. 将生成的 HTTPS URL 粘贴到项目 data/cloud-config.js 的 endpoint 中即可上线！
 */

const crypto = require('crypto');
const db = uniCloud.database();
const col = db.collection('pet_accounts');

const CORS_HEADERS = {
  'Content-Type': 'application/json; charset=utf-8',
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type, Authorization'
};

function respond(body, statusCode = 200) {
  return {
    mpserverlessComposedResponse: true,
    statusCode,
    headers: CORS_HEADERS,
    body: JSON.stringify(body)
  };
}

function hashServerPass(clientHash, salt) {
  return crypto.createHash('sha256').update(`${salt}::${clientHash}`).digest('hex');
}

function sanitizeProfile(doc) {
  return {
    id: doc._id,
    username: doc.username,
    nickname: doc.nickname || doc.username,
    isGuest: false,
    coins: Math.max(0, Math.floor(Number(doc.coins) || 0)),
    diamonds: Math.max(0, Math.floor(Number(doc.diamonds) || 0)),
    wins: Math.max(0, Math.floor(Number(doc.wins) || 0)),
    losses: Math.max(0, Math.floor(Number(doc.losses) || 0)),
    pvpWins: Math.max(0, Math.floor(Number(doc.pvpWins) || 0)),
    pvpLosses: Math.max(0, Math.floor(Number(doc.pvpLosses) || 0)),
    surrenders: Math.max(0, Math.floor(Number(doc.surrenders) || 0)),
    lastDailyCheckin: String(doc.lastDailyCheckin || ''),
    checkinStreak: Math.max(0, Math.floor(Number(doc.checkinStreak) || 0)),
    playerTeamIds: Array.isArray(doc.playerTeamIds) && doc.playerTeamIds.length === 2
      ? doc.playerTeamIds
      : ['aquafennec', 'sproutling'],
    createdAt: doc.createdAt || Date.now(),
    updatedAt: doc.updatedAt || Date.now()
  };
}

exports.main = async (event) => {
  const method = (event.httpMethod || 'POST').toUpperCase();
  if (method === 'OPTIONS') return respond({ ok: true }, 204);

  let payload = {};
  if (method === 'GET') {
    payload = event.queryStringParameters || {};
  } else if (event.body) {
    try {
      const raw = event.isBase64Encoded ? Buffer.from(event.body, 'base64').toString('utf8') : event.body;
      payload = JSON.parse(raw);
    } catch (_) {
      return respond({ ok: false, error: '请求 JSON 格式错误' }, 400);
    }
  }

  const action = String(payload.action || 'health');

  try {
    if (action === 'health') {
      return respond({ ok: true, provider: 'unicloud-aliyun-cn', serverTime: Date.now() });
    }

    if (action === 'register') {
      const username = String(payload.username || '').trim();
      const passwordHash = String(payload.passwordHash || '').trim();
      if (username.length < 2 || username.length > 16 || /\s/.test(username)) {
        return respond({ ok: false, error: '账号昵称需为 2~16 位非空字符' });
      }
      if (!passwordHash || passwordHash.length < 8) {
        return respond({ ok: false, error: '密码校验格式无效' });
      }
      const lower = username.toLowerCase();
      const exists = await col.where({ usernameLower: lower }).limit(1).get();
      if (exists.data && exists.data.length > 0) {
        return respond({ ok: false, error: '该云端账号名已被注册，请直接登录或换一个昵称' });
      }

      const salt = crypto.randomBytes(12).toString('hex');
      const token = crypto.randomBytes(24).toString('hex');
      const base = payload.profile || {};
      const now = Date.now();
      const doc = {
        username,
        usernameLower: lower,
        nickname: username,
        salt,
        passDigest: hashServerPass(passwordHash, salt),
        token,
        coins: Math.max(0, Math.floor(Number(base.coins) || 0)),
        diamonds: Math.max(0, Math.floor(Number(base.diamonds) || 0)),
        wins: Math.max(0, Math.floor(Number(base.wins) || 0)),
        losses: Math.max(0, Math.floor(Number(base.losses) || 0)),
        pvpWins: Math.max(0, Math.floor(Number(base.pvpWins) || 0)),
        pvpLosses: Math.max(0, Math.floor(Number(base.pvpLosses) || 0)),
        surrenders: Math.max(0, Math.floor(Number(base.surrenders) || 0)),
        lastDailyCheckin: String(base.lastDailyCheckin || ''),
        checkinStreak: Math.max(0, Math.floor(Number(base.checkinStreak) || 0)),
        playerTeamIds: Array.isArray(base.playerTeamIds) && base.playerTeamIds.length === 2
          ? base.playerTeamIds
          : ['aquafennec', 'sproutling'],
        createdAt: now,
        updatedAt: now
      };
      const addRes = await col.add(doc);
      doc._id = addRes.id;
      return respond({ ok: true, token, profile: sanitizeProfile(doc) });
    }

    if (action === 'login') {
      const username = String(payload.username || '').trim();
      const passwordHash = String(payload.passwordHash || '').trim();
      const found = await col.where({ usernameLower: username.toLowerCase() }).limit(1).get();
      const doc = found.data && found.data[0];
      if (!doc) {
        return respond({ ok: false, error: '云端未找到该账号，请先注册' });
      }
      if (doc.passDigest !== hashServerPass(passwordHash, doc.salt)) {
        return respond({ ok: false, error: '密码错误，请重试' });
      }
      const token = crypto.randomBytes(24).toString('hex');
      await col.doc(doc._id).update({ token, lastLoginAt: Date.now() });
      return respond({ ok: true, token, profile: sanitizeProfile(doc) });
    }

    if (action === 'sync') {
      const token = String(payload.token || '').trim();
      const p = payload.profile || {};
      if (!token) return respond({ ok: false, error: '登录凭证缺失，请重新登录' }, 401);
      const found = await col.where({ token }).limit(1).get();
      const doc = found.data && found.data[0];
      if (!doc) return respond({ ok: false, error: '登录状态已失效，请重新登录' }, 401);

      const merged = {
        nickname: String(p.nickname || doc.nickname || doc.username).slice(0, 16),
        coins: Math.max(0, Math.floor(Number(p.coins ?? doc.coins) || 0)),
        diamonds: Math.max(0, Math.floor(Number(p.diamonds ?? doc.diamonds) || 0)),
        wins: Math.max(doc.wins || 0, Math.floor(Number(p.wins) || 0)),
        losses: Math.max(doc.losses || 0, Math.floor(Number(p.losses) || 0)),
        pvpWins: Math.max(doc.pvpWins || 0, Math.floor(Number(p.pvpWins) || 0)),
        pvpLosses: Math.max(doc.pvpLosses || 0, Math.floor(Number(p.pvpLosses) || 0)),
        surrenders: Math.max(doc.surrenders || 0, Math.floor(Number(p.surrenders) || 0)),
        lastDailyCheckin: String(p.lastDailyCheckin || doc.lastDailyCheckin || ''),
        checkinStreak: Math.max(doc.checkinStreak || 0, Math.floor(Number(p.checkinStreak) || 0)),
        playerTeamIds: Array.isArray(p.playerTeamIds) && p.playerTeamIds.length === 2
          ? p.playerTeamIds
          : doc.playerTeamIds,
        updatedAt: Date.now()
      };
      await col.doc(doc._id).update(merged);
      return respond({ ok: true, profile: sanitizeProfile({ ...doc, ...merged }) });
    }

    if (action === 'leaderboard') {
      const top = await col.orderBy('wins', 'desc').orderBy('coins', 'desc').limit(20).get();
      const list = (top.data || []).map(d => ({
        nickname: d.nickname || d.username,
        wins: d.wins || 0,
        coins: d.coins || 0
      }));
      return respond({ ok: true, list });
    }

    return respond({ ok: false, error: '未知操作: ' + action }, 400);
  } catch (err) {
    return respond({ ok: false, error: '云端服务异常: ' + (err.message || String(err)) }, 500);
  }
};
