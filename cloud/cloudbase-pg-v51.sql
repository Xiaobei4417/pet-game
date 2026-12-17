-- ============================================================================
-- 宠物对战消消乐 V0.51 — 腾讯云开发 CloudBase (PostgreSQL) 增量升级 SQL
-- 升级内容：
--   1. pet_accounts 表新增：rank_points（排位积分）、owned_pets（已拥有宠物）、shop_pet_purchases（商城购宠次数，用于新人首购 5 折）
--   2. 新建 pet_match_queue 表：支持「在线竞技匹配」与「在线娱乐匹配」纯随机实时撮合（带行级锁防并发冲突）
--   3. 升级 pet_register / pet_login / pet_sync / pet_leaderboard，并新增 pet_match_join / pet_match_poll / pet_match_cancel
-- 使用方式：
--   进入腾讯云开发控制台 -> 数据库 -> PostgreSQL -> SQL 编辑器，全选粘贴点击「执行」即可（可重复安全执行）。
-- ============================================================================

-- 1. 扩展 pet_accounts 字段（兼容老玩家，默认水火草三只基础宠 + 0 积分）
ALTER TABLE public.pet_accounts
  ADD COLUMN IF NOT EXISTS rank_points INTEGER NOT NULL DEFAULT 0 CHECK (rank_points >= 0);

ALTER TABLE public.pet_accounts
  ADD COLUMN IF NOT EXISTS owned_pets JSONB NOT NULL DEFAULT '["aquafennec","sproutling","pyrofox"]'::jsonb;

ALTER TABLE public.pet_accounts
  ADD COLUMN IF NOT EXISTS shop_pet_purchases INTEGER NOT NULL DEFAULT 0 CHECK (shop_pet_purchases >= 0);

CREATE INDEX IF NOT EXISTS idx_pet_accounts_rank_v51
  ON public.pet_accounts (rank_points DESC, wins DESC, coins DESC);

-- 2. 新建在线随机匹配队列表（同样开启 RLS，仅允许走安全 RPC）
CREATE TABLE IF NOT EXISTS public.pet_match_queue (
  id                   TEXT PRIMARY KEY,
  mode                 TEXT NOT NULL CHECK (mode IN ('ranked', 'casual')),
  account_id           TEXT NOT NULL,
  nickname             TEXT NOT NULL,
  rank_points          INTEGER NOT NULL DEFAULT 0,
  team_ids             JSONB NOT NULL DEFAULT '["aquafennec","sproutling"]'::jsonb,
  room_code            TEXT NOT NULL,
  status               TEXT NOT NULL DEFAULT 'waiting' CHECK (status IN ('waiting', 'matched', 'cancelled')),
  opponent_name        TEXT NOT NULL DEFAULT '',
  opponent_rank_points INTEGER NOT NULL DEFAULT 0,
  created_at           BIGINT NOT NULL DEFAULT (EXTRACT(EPOCH FROM now()) * 1000)::BIGINT,
  updated_at           BIGINT NOT NULL DEFAULT (EXTRACT(EPOCH FROM now()) * 1000)::BIGINT
);

CREATE INDEX IF NOT EXISTS idx_pet_match_queue_waiting
  ON public.pet_match_queue (mode, status, updated_at);

ALTER TABLE public.pet_match_queue ENABLE ROW LEVEL SECURITY;

-- 3. 更新 profile 序列化函数（新增 rankPoints / ownedPets / shopPetPurchases）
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
    'rankPoints', r.rank_points,
    'wins', r.wins,
    'losses', r.losses,
    'pvpWins', r.pvp_wins,
    'pvpLosses', r.pvp_losses,
    'surrenders', r.surrenders,
    'lastDailyCheckin', r.last_daily_checkin,
    'checkinStreak', r.checkin_streak,
    'ownedPets', r.owned_pets,
    'shopPetPurchases', r.shop_pet_purchases,
    'playerTeamIds', r.player_team_ids,
    'createdAt', r.created_at,
    'updatedAt', r.updated_at
  );
$$;

-- 4. 升级注册 RPC（支持继承游客排位分、已解锁宠物与首购记录）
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
  v_owned   JSONB;
  v_coins   INTEGER;
  v_diam    INTEGER;
  v_rp      INTEGER;
  v_purch   INTEGER;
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

  v_coins := LEAST(5000, GREATEST(0, COALESCE((p_profile->>'coins')::INTEGER, 0)));
  v_diam  := LEAST(200,  GREATEST(0, COALESCE((p_profile->>'diamonds')::INTEGER, 0)));
  v_rp    := LEAST(1000, GREATEST(0, COALESCE((p_profile->>'rankPoints')::INTEGER, 0)));
  v_purch := LEAST(2,    GREATEST(0, COALESCE((p_profile->>'shopPetPurchases')::INTEGER, 0)));

  v_owned := CASE
    WHEN jsonb_typeof(p_profile->'ownedPets') = 'array' AND jsonb_array_length(p_profile->'ownedPets') >= 3
    THEN p_profile->'ownedPets'
    ELSE '["aquafennec","sproutling","pyrofox"]'::jsonb
  END;

  v_team := CASE
    WHEN jsonb_typeof(p_profile->'playerTeamIds') = 'array' AND jsonb_array_length(p_profile->'playerTeamIds') = 2
    THEN p_profile->'playerTeamIds'
    ELSE '["aquafennec","sproutling"]'::jsonb
  END;

  INSERT INTO public.pet_accounts (
    id, username, username_lower, nickname, salt, pass_digest, session_token,
    coins, diamonds, rank_points, wins, losses, pvp_wins, pvp_losses, surrenders,
    last_daily_checkin, checkin_streak, owned_pets, shop_pet_purchases, player_team_ids,
    created_at, updated_at, last_login_at
  ) VALUES (
    v_id, v_user, v_lower, v_user, v_salt, v_digest, v_token,
    v_coins, v_diam, v_rp,
    GREATEST(0, COALESCE((p_profile->>'wins')::INTEGER, 0)),
    GREATEST(0, COALESCE((p_profile->>'losses')::INTEGER, 0)),
    GREATEST(0, COALESCE((p_profile->>'pvpWins')::INTEGER, 0)),
    GREATEST(0, COALESCE((p_profile->>'pvpLosses')::INTEGER, 0)),
    GREATEST(0, COALESCE((p_profile->>'surrenders')::INTEGER, 0)),
    COALESCE(p_profile->>'lastDailyCheckin', ''),
    GREATEST(0, COALESCE((p_profile->>'checkinStreak')::INTEGER, 0)),
    v_owned, v_purch, v_team, v_now, v_now, v_now
  )
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'ok', true,
    'token', v_token,
    'profile', public._pet_row_to_profile(v_row)
  );
END;
$$;

-- 5. 升级同步 RPC（同步排位分、商城已购宠物、首购次数与金币扣减）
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
  v_new_rp   INTEGER;
  v_owned    JSONB;
  v_team     JSONB;
BEGIN
  IF char_length(v_tok) < 16 THEN
    RETURN jsonb_build_object('ok', false, 'error', '登录凭证无效，请重新登录');
  END IF;

  SELECT * INTO v_row FROM public.pet_accounts WHERE session_token = v_tok LIMIT 1;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', '登录状态已失效（可能在其他设备登录），请重新登录');
  END IF;

  v_new_coin := GREATEST(0, COALESCE((p_profile->>'coins')::INTEGER, v_row.coins));
  IF v_new_coin > v_row.coins + 1500 THEN
    v_new_coin := v_row.coins + 1500;
  END IF;

  v_new_diam := GREATEST(0, COALESCE((p_profile->>'diamonds')::INTEGER, v_row.diamonds));
  IF v_new_diam > v_row.diamonds + 50 THEN
    v_new_diam := v_row.diamonds + 50;
  END IF;

  -- 排位积分允许上浮/下调，单次同步增幅上限 +120 防异常刷分
  v_new_rp := GREATEST(0, COALESCE((p_profile->>'rankPoints')::INTEGER, v_row.rank_points));
  IF v_new_rp > v_row.rank_points + 120 THEN
    v_new_rp := v_row.rank_points + 120;
  END IF;

  v_owned := CASE
    WHEN jsonb_typeof(p_profile->'ownedPets') = 'array' AND jsonb_array_length(p_profile->'ownedPets') >= 3
    THEN p_profile->'ownedPets'
    ELSE v_row.owned_pets
  END;

  v_team := CASE
    WHEN jsonb_typeof(p_profile->'playerTeamIds') = 'array' AND jsonb_array_length(p_profile->'playerTeamIds') = 2
    THEN p_profile->'playerTeamIds'
    ELSE v_row.player_team_ids
  END;

  UPDATE public.pet_accounts
  SET
    coins              = v_new_coin,
    diamonds           = v_new_diam,
    rank_points        = v_new_rp,
    wins               = GREATEST(v_row.wins,       COALESCE((p_profile->>'wins')::INTEGER, v_row.wins)),
    losses             = GREATEST(v_row.losses,     COALESCE((p_profile->>'losses')::INTEGER, v_row.losses)),
    pvp_wins           = GREATEST(v_row.pvp_wins,   COALESCE((p_profile->>'pvpWins')::INTEGER, v_row.pvp_wins)),
    pvp_losses         = GREATEST(v_row.pvp_losses, COALESCE((p_profile->>'pvpLosses')::INTEGER, v_row.pvp_losses)),
    surrenders         = GREATEST(v_row.surrenders, COALESCE((p_profile->>'surrenders')::INTEGER, v_row.surrenders)),
    last_daily_checkin = GREATEST(v_row.last_daily_checkin, COALESCE(p_profile->>'lastDailyCheckin', v_row.last_daily_checkin)),
    checkin_streak     = GREATEST(v_row.checkin_streak, COALESCE((p_profile->>'checkinStreak')::INTEGER, v_row.checkin_streak)),
    owned_pets         = v_owned,
    shop_pet_purchases = GREATEST(v_row.shop_pet_purchases, COALESCE((p_profile->>'shopPetPurchases')::INTEGER, v_row.shop_pet_purchases)),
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

-- 6. 升级排行榜 RPC（按竞技排位积分 -> 胜场 -> 金币排序）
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
      'rankPoints', rank_points,
      'wins', wins,
      'coins', coins,
      'diamonds', diamonds
    ) AS item
    FROM public.pet_accounts
    ORDER BY rank_points DESC, wins DESC, coins DESC, created_at ASC
    LIMIT v_lim
  ) t;

  RETURN jsonb_build_object('ok', true, 'list', v_list);
END;
$$;

-- 7. 在线纯随机匹配：加入队列 / 原子撮合（FOR UPDATE SKIP LOCKED 杜绝双人抢同一对手）
CREATE OR REPLACE FUNCTION public.pet_match_join(
  p_mode        TEXT,
  p_account_id  TEXT,
  p_nickname    TEXT,
  p_rank_points INTEGER DEFAULT 0,
  p_team_ids    JSONB DEFAULT '["aquafennec","sproutling"]'::jsonb,
  p_room_code   TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_mode   TEXT := CASE WHEN p_mode = 'ranked' THEN 'ranked' ELSE 'casual' END;
  v_acc    TEXT := btrim(COALESCE(p_account_id, ''));
  v_nick   TEXT := LEFT(btrim(COALESCE(p_nickname, '驯宠师')), 16);
  v_rp     INTEGER := GREATEST(0, COALESCE(p_rank_points, 0));
  v_now    BIGINT := (EXTRACT(EPOCH FROM now()) * 1000)::BIGINT;
  v_code   TEXT := CASE WHEN p_room_code ~ '^\d{6}$' THEN p_room_code ELSE lpad((100000 + floor(random() * 900000))::TEXT, 6, '0') END;
  v_ticket TEXT;
  v_opp    public.pet_match_queue;
BEGIN
  IF v_acc = '' THEN
    v_acc := 'anon_' || substr(md5(random()::text || v_now::text), 1, 10);
  END IF;

  -- 清理 35 秒无心跳的超时队列，以及自身旧的等待单
  DELETE FROM public.pet_match_queue WHERE updated_at < v_now - 35000;
  DELETE FROM public.pet_match_queue WHERE account_id = v_acc AND status = 'waiting';

  -- 纯随机挑选一位同模式正在等待的对手并加行锁
  SELECT * INTO v_opp
  FROM public.pet_match_queue
  WHERE mode = v_mode
    AND status = 'waiting'
    AND account_id <> v_acc
  ORDER BY random()
  LIMIT 1
  FOR UPDATE SKIP LOCKED;

  IF FOUND THEN
    UPDATE public.pet_match_queue
    SET status = 'matched',
        opponent_name = v_nick,
        opponent_rank_points = v_rp,
        updated_at = v_now
    WHERE id = v_opp.id;

    RETURN jsonb_build_object(
      'ok', true,
      'matched', true,
      'role', 'guest',
      'mode', v_mode,
      'roomCode', v_opp.room_code,
      'opponentName', v_opp.nickname,
      'opponentRankPoints', v_opp.rank_points
    );
  END IF;

  v_ticket := 'mq_' || substr(md5(v_acc || v_now::text || random()::text), 1, 16);
  INSERT INTO public.pet_match_queue (
    id, mode, account_id, nickname, rank_points, team_ids, room_code, status, created_at, updated_at
  ) VALUES (
    v_ticket, v_mode, v_acc, v_nick, v_rp, COALESCE(p_team_ids, '["aquafennec","sproutling"]'::jsonb), v_code, 'waiting', v_now, v_now
  );

  RETURN jsonb_build_object(
    'ok', true,
    'matched', false,
    'ticketId', v_ticket,
    'role', 'host',
    'mode', v_mode,
    'roomCode', v_code
  );
END;
$$;

-- 8. 匹配心跳轮询
CREATE OR REPLACE FUNCTION public.pet_match_poll(p_ticket_id TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_now BIGINT := (EXTRACT(EPOCH FROM now()) * 1000)::BIGINT;
  v_row public.pet_match_queue;
BEGIN
  SELECT * INTO v_row FROM public.pet_match_queue WHERE id = btrim(COALESCE(p_ticket_id, '')) LIMIT 1;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', true, 'status', 'expired');
  END IF;

  IF v_row.status = 'waiting' THEN
    UPDATE public.pet_match_queue SET updated_at = v_now WHERE id = v_row.id;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'status', v_row.status,
    'mode', v_row.mode,
    'roomCode', v_row.room_code,
    'opponentName', v_row.opponent_name,
    'opponentRankPoints', v_row.opponent_rank_points
  );
END;
$$;

-- 9. 取消匹配
CREATE OR REPLACE FUNCTION public.pet_match_cancel(p_ticket_id TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  DELETE FROM public.pet_match_queue WHERE id = btrim(COALESCE(p_ticket_id, ''));
  RETURN jsonb_build_object('ok', true);
END;
$$;

-- 授予前端 Publishable Key 调用权限
GRANT EXECUTE ON FUNCTION public.pet_register(TEXT, TEXT, JSONB) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.pet_sync(TEXT, JSONB) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.pet_leaderboard(INTEGER) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.pet_match_join(TEXT, TEXT, TEXT, INTEGER, JSONB, TEXT) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.pet_match_poll(TEXT) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.pet_match_cancel(TEXT) TO PUBLIC;

NOTIFY pgrst, 'reload schema';
