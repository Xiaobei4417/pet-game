-- ============================================================================
-- 宠物对战消消乐 V0.50 — 腾讯云开发 CloudBase (PostgreSQL) 账号系统一键初始化 SQL
-- 使用方式：
--   进入腾讯云开发控制台 -> 数据库 -> PostgreSQL -> SQL 编辑器，全选粘贴本文件点击「执行」即可。
-- 安全设计：
--   1. pet_accounts 表开启 RLS 行级安全且不开放匿名直接读写，防止 F12 偷看密码或直接篡改表数据。
--   2. 前端统一通过以下 5 个 SECURITY DEFINER RPC 函数进行注册/登录/同步/查榜，自带防刷校验。
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.pet_accounts (
  id                 TEXT PRIMARY KEY,
  username           TEXT NOT NULL,
  username_lower     TEXT NOT NULL UNIQUE,
  nickname           TEXT NOT NULL,
  salt               TEXT NOT NULL,
  pass_digest        TEXT NOT NULL,
  session_token      TEXT NOT NULL DEFAULT '',
  coins              INTEGER NOT NULL DEFAULT 0 CHECK (coins >= 0),
  diamonds           INTEGER NOT NULL DEFAULT 0 CHECK (diamonds >= 0),
  wins               INTEGER NOT NULL DEFAULT 0 CHECK (wins >= 0),
  losses             INTEGER NOT NULL DEFAULT 0 CHECK (losses >= 0),
  pvp_wins           INTEGER NOT NULL DEFAULT 0 CHECK (pvp_wins >= 0),
  pvp_losses         INTEGER NOT NULL DEFAULT 0 CHECK (pvp_losses >= 0),
  surrenders         INTEGER NOT NULL DEFAULT 0 CHECK (surrenders >= 0),
  last_daily_checkin TEXT NOT NULL DEFAULT '',
  checkin_streak     INTEGER NOT NULL DEFAULT 0 CHECK (checkin_streak >= 0),
  player_team_ids    JSONB NOT NULL DEFAULT '["aquafennec","sproutling"]'::jsonb,
  created_at         BIGINT NOT NULL DEFAULT (EXTRACT(EPOCH FROM now()) * 1000)::BIGINT,
  updated_at         BIGINT NOT NULL DEFAULT (EXTRACT(EPOCH FROM now()) * 1000)::BIGINT,
  last_login_at      BIGINT NOT NULL DEFAULT (EXTRACT(EPOCH FROM now()) * 1000)::BIGINT
);

CREATE INDEX IF NOT EXISTS idx_pet_accounts_rank ON public.pet_accounts (wins DESC, coins DESC);
CREATE INDEX IF NOT EXISTS idx_pet_accounts_token ON public.pet_accounts (session_token);

-- 开启行级安全（禁止匿名直接操作表，只能走下方安全 RPC）
ALTER TABLE public.pet_accounts ENABLE ROW LEVEL SECURITY;

-- 辅助函数：将一行记录序列化为前端标准 profile JSON（绝不返回 salt / pass_digest / session_token）
CREATE OR REPLACE FUNCTION public._pet_row_to_profile(r public.pet_accounts)
RETURNS JSONB
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT jsonb_build_object(
    'id', r.id,
    'username', r.username,
    'nickname', r.nickname,
    'isGuest', false,
    'coins', r.coins,
    'diamonds', r.diamonds,
    'wins', r.wins,
    'losses', r.losses,
    'pvpWins', r.pvp_wins,
    'pvpLosses', r.pvp_losses,
    'surrenders', r.surrenders,
    'lastDailyCheckin', r.last_daily_checkin,
    'checkinStreak', r.checkin_streak,
    'playerTeamIds', r.player_team_ids,
    'createdAt', r.created_at,
    'updatedAt', r.updated_at
  );
$$;

-- 1. 健康检查
CREATE OR REPLACE FUNCTION public.pet_health()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  RETURN jsonb_build_object(
    'ok', true,
    'provider', 'tencent-cloudbase-pg',
    'serverTime', (EXTRACT(EPOCH FROM now()) * 1000)::BIGINT
  );
END;
$$;

-- 2. 账号注册（免邮箱免短信，昵称 + 密码即可，支持继承游客初始进度）
CREATE OR REPLACE FUNCTION public.pet_register(
  p_username  TEXT,
  p_pass_hash TEXT,
  p_profile   JSONB DEFAULT '{}'::jsonb
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_user    TEXT := btrim(COALESCE(p_username, ''));
  v_lower   TEXT := lower(btrim(COALESCE(p_username, '')));
  v_hash    TEXT := btrim(COALESCE(p_pass_hash, ''));
  v_salt    TEXT;
  v_digest  TEXT;
  v_token   TEXT;
  v_id      TEXT;
  v_now     BIGINT := (EXTRACT(EPOCH FROM now()) * 1000)::BIGINT;
  v_team    JSONB;
  v_coins   INTEGER;
  v_diam    INTEGER;
  v_row     public.pet_accounts;
BEGIN
  IF char_length(v_user) < 2 OR char_length(v_user) > 16 OR v_user ~ '\s' THEN
    RETURN jsonb_build_object('ok', false, 'error', '账号昵称需为 2~16 位非空字符');
  END IF;
  IF char_length(v_hash) < 8 THEN
    RETURN jsonb_build_object('ok', false, 'error', '密码格式无效');
  END IF;
  IF EXISTS (SELECT 1 FROM public.pet_accounts WHERE username_lower = v_lower) THEN
    RETURN jsonb_build_object('ok', false, 'error', '该账号名已被注册，请直接登录或换一个昵称');
  END IF;

  v_salt   := md5(random()::text || clock_timestamp()::text || v_user);
  v_digest := md5(v_salt || '::' || v_hash || '::tcb_pet_v50');
  v_token  := md5(random()::text || clock_timestamp()::text || v_salt) || md5(clock_timestamp()::text || random()::text || v_lower);
  v_id     := 'tcb_' || substr(md5(v_lower || v_now::text || random()::text), 1, 16);

  -- 注册继承游客进度时做合理上限防护
  v_coins := LEAST(5000, GREATEST(0, COALESCE((p_profile->>'coins')::INTEGER, 0)));
  v_diam  := LEAST(200,  GREATEST(0, COALESCE((p_profile->>'diamonds')::INTEGER, 0)));
  v_team  := CASE
    WHEN jsonb_typeof(p_profile->'playerTeamIds') = 'array' AND jsonb_array_length(p_profile->'playerTeamIds') = 2
    THEN p_profile->'playerTeamIds'
    ELSE '["aquafennec","sproutling"]'::jsonb
  END;

  INSERT INTO public.pet_accounts (
    id, username, username_lower, nickname, salt, pass_digest, session_token,
    coins, diamonds, wins, losses, pvp_wins, pvp_losses, surrenders,
    last_daily_checkin, checkin_streak, player_team_ids,
    created_at, updated_at, last_login_at
  ) VALUES (
    v_id, v_user, v_lower, v_user, v_salt, v_digest, v_token,
    v_coins, v_diam,
    GREATEST(0, COALESCE((p_profile->>'wins')::INTEGER, 0)),
    GREATEST(0, COALESCE((p_profile->>'losses')::INTEGER, 0)),
    GREATEST(0, COALESCE((p_profile->>'pvpWins')::INTEGER, 0)),
    GREATEST(0, COALESCE((p_profile->>'pvpLosses')::INTEGER, 0)),
    GREATEST(0, COALESCE((p_profile->>'surrenders')::INTEGER, 0)),
    COALESCE(p_profile->>'lastDailyCheckin', ''),
    GREATEST(0, COALESCE((p_profile->>'checkinStreak')::INTEGER, 0)),
    v_team, v_now, v_now, v_now
  )
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'ok', true,
    'token', v_token,
    'profile', public._pet_row_to_profile(v_row)
  );
END;
$$;

-- 3. 账号登录（校验密码并签发新 session_token）
CREATE OR REPLACE FUNCTION public.pet_login(
  p_username  TEXT,
  p_pass_hash TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_lower  TEXT := lower(btrim(COALESCE(p_username, '')));
  v_hash   TEXT := btrim(COALESCE(p_pass_hash, ''));
  v_now    BIGINT := (EXTRACT(EPOCH FROM now()) * 1000)::BIGINT;
  v_token  TEXT;
  v_row    public.pet_accounts;
BEGIN
  SELECT * INTO v_row FROM public.pet_accounts WHERE username_lower = v_lower LIMIT 1;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', '云端未找到该账号，请先注册');
  END IF;

  IF v_row.pass_digest <> md5(v_row.salt || '::' || v_hash || '::tcb_pet_v50') THEN
    RETURN jsonb_build_object('ok', false, 'error', '密码不正确，请检查后重试');
  END IF;

  v_token := md5(random()::text || clock_timestamp()::text || v_row.id) || md5(clock_timestamp()::text || random()::text || v_lower);

  UPDATE public.pet_accounts
  SET session_token = v_token, last_login_at = v_now
  WHERE id = v_row.id
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'ok', true,
    'token', v_token,
    'profile', public._pet_row_to_profile(v_row)
  );
END;
$$;

-- 4. 进度同步（校验 session_token + 单次增量防异常刷币校验）
CREATE OR REPLACE FUNCTION public.pet_sync(
  p_token   TEXT,
  p_profile JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_tok      TEXT := btrim(COALESCE(p_token, ''));
  v_now      BIGINT := (EXTRACT(EPOCH FROM now()) * 1000)::BIGINT;
  v_row      public.pet_accounts;
  v_new_coin INTEGER;
  v_new_diam INTEGER;
  v_team     JSONB;
BEGIN
  IF char_length(v_tok) < 16 THEN
    RETURN jsonb_build_object('ok', false, 'error', '登录凭证无效，请重新登录');
  END IF;

  SELECT * INTO v_row FROM public.pet_accounts WHERE session_token = v_tok LIMIT 1;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', '登录状态已失效（可能在其他设备登录），请重新登录');
  END IF;

  -- 单次同步防刷护栏：单次允许最高合理增长 1500 金币 / 50 钻石（兼容多局离线缓存补推）
  v_new_coin := GREATEST(0, COALESCE((p_profile->>'coins')::INTEGER, v_row.coins));
  IF v_new_coin > v_row.coins + 1500 THEN
    v_new_coin := v_row.coins + 1500;
  END IF;

  v_new_diam := GREATEST(0, COALESCE((p_profile->>'diamonds')::INTEGER, v_row.diamonds));
  IF v_new_diam > v_row.diamonds + 50 THEN
    v_new_diam := v_row.diamonds + 50;
  END IF;

  v_team := CASE
    WHEN jsonb_typeof(p_profile->'playerTeamIds') = 'array' AND jsonb_array_length(p_profile->'playerTeamIds') = 2
    THEN p_profile->'playerTeamIds'
    ELSE v_row.player_team_ids
  END;

  UPDATE public.pet_accounts
  SET
    coins              = v_new_coin,
    diamonds           = v_new_diam,
    wins               = GREATEST(v_row.wins,       COALESCE((p_profile->>'wins')::INTEGER, v_row.wins)),
    losses             = GREATEST(v_row.losses,     COALESCE((p_profile->>'losses')::INTEGER, v_row.losses)),
    pvp_wins           = GREATEST(v_row.pvp_wins,   COALESCE((p_profile->>'pvpWins')::INTEGER, v_row.pvp_wins)),
    pvp_losses         = GREATEST(v_row.pvp_losses, COALESCE((p_profile->>'pvpLosses')::INTEGER, v_row.pvp_losses)),
    surrenders         = GREATEST(v_row.surrenders, COALESCE((p_profile->>'surrenders')::INTEGER, v_row.surrenders)),
    last_daily_checkin = GREATEST(v_row.last_daily_checkin, COALESCE(p_profile->>'lastDailyCheckin', v_row.last_daily_checkin)),
    checkin_streak     = GREATEST(v_row.checkin_streak, COALESCE((p_profile->>'checkinStreak')::INTEGER, v_row.checkin_streak)),
    player_team_ids    = v_team,
    updated_at         = v_now
  WHERE id = v_row.id
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'ok', true,
    'profile', public._pet_row_to_profile(v_row)
  );
END;
$$;

-- 5. 全服排行榜（仅公开昵称/胜场/金币/钻石，不泄露任何隐私字段）
CREATE OR REPLACE FUNCTION public.pet_leaderboard(p_limit INTEGER DEFAULT 20)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_lim  INTEGER := LEAST(50, GREATEST(1, COALESCE(p_limit, 20)));
  v_list JSONB;
BEGIN
  SELECT COALESCE(jsonb_agg(item), '[]'::jsonb) INTO v_list
  FROM (
    SELECT jsonb_build_object(
      'nickname', nickname,
      'wins', wins,
      'coins', coins,
      'diamonds', diamonds
    ) AS item
    FROM public.pet_accounts
    ORDER BY wins DESC, coins DESC, created_at ASC
    LIMIT v_lim
  ) t;

  RETURN jsonb_build_object('ok', true, 'list', v_list);
END;
$$;

-- 允许前端 Publishable Key (anon) 调用以上 5 个安全 RPC
GRANT EXECUTE ON FUNCTION public.pet_health() TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.pet_register(TEXT, TEXT, JSONB) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.pet_login(TEXT, TEXT) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.pet_sync(TEXT, JSONB) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.pet_leaderboard(INTEGER) TO PUBLIC;

-- 立即刷新 PostgREST Schema 缓存
NOTIFY pgrst, 'reload schema';
