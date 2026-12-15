-- ForeverFX Core: combat event inference for WoW: Forever (no combat log),
-- shuffle-bag clip selection, sound playback, SavedVariables, and slash commands.

local ADDON_NAME, ns = ...;
local M = ns.MANIFEST;
local META = M.meta;
local AUDIO = M.audio;

ns.SPOTS = { "crit", "hurt", "tank", "kill" };
ns.SPOT_LABELS = { crit = "Crit", hurt = "Hurt", tank = "Tanking", kill = "Kill" };
ns.MIX = "mix";

local ACTION_SPOT = {
	crit = "crit",
	small = "crit",
	milestone = "crit",
	streak = "crit",
	hurt = "hurt",
	death = "hurt",
	dodge = "tank",
	parry = "tank",
	kill = "kill",
};

local DEFAULT_POS = { x = 40, y = 140 };
local SMALL_GAP = 0.2;
local DODGE_GAP = 0.2;
local DEATH_DELAY = 0.8;
local SWING_SLACK = 0.15;
local SWING_WINDOW = 1.0;
local CAST_WINDOW = 1.5;
local KILL_WINDOW = 0.3;
local HISTORY_LIMIT = 15;
local MIN_HISTORY = 3;
local CRIT_FACTOR = 1.3;
local RANGED_SWING = 2;

local HURT_TEXT_EVENTS = {
	DAMAGE_CRIT = true,
	SPELL_DAMAGE_CRIT = true,
};

local db;
local debugMode = false;
local lastCrit, lastSmall, lastHurt, lastDodge = 0, 0, 0, 0;
local lastSwing, lastCast = -100, -100;
local channeling = false;
local sessionCrits = 0;
local sessionBest = nil;
local pendingCrit = nil;
local pendingHit = nil;
local hitHistory = {};
local bags = {};
local newClips = {};
local newCount = 0;

local packsById = {};
local fontsById = {};
for _, pack in ipairs(M.packs or {}) do
	packsById[pack.id] = pack;
end
for _, font in ipairs(M.fonts or {}) do
	fontsById[font.id] = font;
end

local function FirstPackId()
	return M.packs and M.packs[1] and M.packs[1].id or "default";
end

local function NotSecret(val)
	if issecretvalue and issecretvalue(val) then
		return nil;
	end
	return val;
end

local function AccentPrefix()
	local c = META.accentColor or { 1.0, 0.78, 0.25 };
	local hex = ("%02x%02x%02x"):format(
		math.floor(c[1] * 255 + 0.5),
		math.floor(c[2] * 255 + 0.5),
		math.floor(c[3] * 255 + 0.5)
	);
	return "|cff" .. hex .. META.title .. "|r";
end

local function PrintMsg(msg)
	print(AccentPrefix() .. ": " .. msg);
end

local function Debug(...)
	if debugMode then
		print(AccentPrefix() .. " [dbg]", ...);
	end
end

function ns.GetPack(packId)
	return packsById[packId] or packsById[FirstPackId()];
end

function ns.GetAction(packId, actionId)
	local pack = ns.GetPack(packId);
	if not pack or not pack.actions then
		return nil;
	end
	return pack.actions[actionId];
end

function ns.ResolveFont(fontId)
	if fontId and fontsById[fontId] then
		return fontsById[fontId].path;
	end
	if M.fonts and M.fonts[1] then
		return M.fonts[1].path;
	end
	return "Fonts\\FRIZQT__.TTF";
end

function ns.SafeSetFont(fs, fontPath, size, outline)
	local sz = math.max(6, size or 14);
	local fl = outline or "";
	if not (fontPath and fs:SetFont(fontPath, sz, fl)) then
		fs:SetFont("Fonts\\FRIZQT__.TTF", sz, fl);
	end
end

function ns.SetFrameAngle(pivot, degrees, holdSeconds)
	if not pivot then
		return;
	end
	if not pivot.rotGroup then
		pivot.rotGroup = pivot:CreateAnimationGroup();
		pivot.rotAnim = pivot.rotGroup:CreateAnimation("Rotation");
		pivot.rotAnim:SetOrigin("CENTER", 0, 0);
		pivot.rotAnim:SetOrder(1);
		pivot.rotAnim:SetDuration(0.01);
	end
	pivot.rotGroup:Stop();
	if degrees and math.abs(degrees) > 0.05 then
		pivot.rotAnim:SetDegrees(degrees);
		pivot.rotAnim:SetEndDelay(holdSeconds or 30);
		pivot.rotGroup:Play();
	end
end

local lastTiltAngle = 0;
function ns.RandomTiltAngle(scaleFactor)
	local maxDeg = (db and db.randomTilt) or 0;
	maxDeg = maxDeg * (scaleFactor or 1.0);
	if maxDeg <= 0.05 then
		return 0;
	end
	local limit = math.floor(maxDeg * 10 + 0.5);
	local deg = math.random(-limit, limit) / 10;
	if maxDeg >= 4 and (math.abs(deg) < 1.5 or math.abs(deg - lastTiltAngle) < 2.0) then
		local sign = lastTiltAngle > 0 and -1 or 1;
		deg = sign * (math.random(math.max(15, math.floor(limit * 0.35)), limit) / 10);
	end
	lastTiltAngle = deg;
	return deg;
end

function ns.FormatCount(n)
	local s, k = tostring(math.floor(n or 0)), 1;
	while k > 0 do
		s, k = s:gsub("^(%d+)(%d%d%d)", "%1,%2");
	end
	return s;
end

local function CharacterKey()
	return (UnitName("player") or "Unknown") .. "-" .. (GetRealmName() or "Realm");
end

local function CountsChanged()
	if ns.UpdateCounter then
		ns.UpdateCounter();
	end
	if ns.RefreshCritCount then
		ns.RefreshCritCount();
	end
end

function ns.CritCounts()
	local key = CharacterKey();
	return sessionCrits, (db and db.critCounts[key]) or 0, sessionBest, db and db.bestCrits[key];
end

function ns.ResetCrits()
	local key = CharacterKey();
	db.critCounts[key] = nil;
	db.bestCrits[key] = nil;
	sessionCrits = 0;
	sessionBest = nil;
	CountsChanged();
end

local function CountCrit(amount)
	local key = CharacterKey();
	local total = (db.critCounts[key] or 0) + 1;
	db.critCounts[key] = total;
	sessionCrits = sessionCrits + 1;
	if amount and amount > 0 then
		sessionBest = math.max(sessionBest or 0, amount);
		db.bestCrits[key] = math.max(db.bestCrits[key] or 0, amount);
	end
	CountsChanged();
	return total;
end

local function Silenced()
	if IsInRaid() then
		return db.offInRaid;
	end
	return IsInGroup() and db.offInParty;
end

function ns.SpotOf(actionId)
	return ACTION_SPOT[actionId] or "crit";
end

function ns.ResetPositions()
	for _, spot in ipairs(ns.SPOTS) do
		db.bubblePos[spot] = { x = DEFAULT_POS.x, y = DEFAULT_POS.y };
	end
	if ns.RefreshPlacing then
		ns.RefreshPlacing();
	end
end

function ns.IsNewClip(clipId)
	return newClips[clipId] == true;
end

function ns.IsGroupEnabled(packId, groupId)
	if not groupId then
		return true;
	end
	local key = packId .. ":" .. groupId;
	return not db.groupOff[key];
end

function ns.SetGroupEnabled(packId, groupId, enabled)
	local key = packId .. ":" .. groupId;
	db.groupOff[key] = not enabled;
	wipe(bags);
end

function ns.GetTankUse(clip)
	if db.tankUse[clip.id] then
		return db.tankUse[clip.id];
	end
	if clip.tankUse then
		return clip.tankUse;
	end
	if strfind(strlower(clip.file or ""), "parry", 1, true) then
		return "parry";
	end
	return "both";
end

function ns.SetTankUse(clipId, use)
	db.tankUse[clipId] = use;
	bags.dodge = nil;
	bags.parry = nil;
end

function ns.IsClipEnabled(clip)
	return not db.muted[clip.id];
end

function ns.SetClipEnabled(actionId, clipId, enabled)
	if enabled then
		db.muted[clipId] = nil;
	else
		db.muted[clipId] = true;
	end
	bags[actionId] = nil;
	if actionId == "dodge" then
		bags.parry = nil;
	end
end

function ns.SetPack(packId)
	db.pack = packId;
	if ns.EndStreak then
		ns.EndStreak();
	end
	wipe(bags);
end

local function SelectedPacks()
	local list = {};
	if db.pack == ns.MIX then
		for _, pack in ipairs(M.packs or {}) do
			if pack.includeInMix ~= false then
				list[#list + 1] = pack;
			end
		end
	else
		local p = packsById[db.pack];
		if p then
			list[1] = p;
		end
	end
	if #list == 0 and M.packs and M.packs[1] then
		list[1] = M.packs[1];
	end
	return list;
end

function ns.GetClips(actionId)
	local out = {};
	local lookup = actionId == "parry" and "dodge" or actionId;
	for _, pack in ipairs(SelectedPacks()) do
		local act = pack.actions and pack.actions[lookup];
		if act and act.clips then
			for _, clip in ipairs(act.clips) do
				out[#out + 1] = {
					packId = pack.id,
					packLabel = pack.label,
					action = act,
					clip = clip,
				};
			end
		end
	end
	return out;
end

local function BuildPool(actionId)
	local pool = {};
	local skipTank = nil;
	if actionId == "dodge" then
		skipTank = "parry";
	elseif actionId == "parry" then
		skipTank = "dodge";
	end
	for _, entry in ipairs(ns.GetClips(actionId)) do
		local clip = entry.clip;
		if ns.IsClipEnabled(clip)
			and ns.IsGroupEnabled(entry.packId, clip.group)
			and (not skipTank or ns.GetTankUse(clip) ~= skipTank) then
			pool[#pool + 1] = entry;
		end
	end
	return pool;
end

local function NextEntry(actionId)
	local bag = bags[actionId];
	if not bag or bag.pos > #bag then
		local pool = BuildPool(actionId);
		if #pool == 0 then
			return nil;
		end
		for i = #pool, 2, -1 do
			local j = math.random(i);
			pool[i], pool[j] = pool[j], pool[i];
		end
		local previous = bag and bag[#bag];
		if #pool > 1 and previous and pool[1].clip.id == previous.clip.id then
			pool[1], pool[#pool] = pool[#pool], pool[1];
		end
		pool.pos = 1;
		bags[actionId] = pool;
		bag = pool;
	end
	local entry = bag[bag.pos];
	bag.pos = bag.pos + 1;
	return entry;
end

local function ResolveSoundPath(clip)
	if not clip or not clip.path then
		return nil;
	end
	if clip.hasLevels then
		return clip.path:format(db.volume);
	end
	return clip.path;
end

function ns.ResolveSoundPath(clip)
	return ResolveSoundPath(clip);
end

function ns.PlayClip(actionId, entry, overrideSpot, count, overrideText, scaleBoost)
	if not entry then
		return false;
	end
	local packId = entry.packId;
	local clip = entry.clip;
	local spot = overrideSpot or (entry.action and entry.action.spot) or ns.SpotOf(actionId);
	if db.bubbles and ns.ShowPopup then
		local pos = db.bubblePos[spot] or DEFAULT_POS;
		ns.ShowPopup({
			actionId = actionId,
			packId = packId,
			clip = clip,
			spot = spot,
			x = pos.x,
			y = pos.y,
			text = overrideText,
			count = db.bubbleCount and count or nil,
			scaleBoost = scaleBoost,
		});
	end
	if ns.IsStreakActive and ns.IsStreakActive() and actionId ~= "streak" and actionId ~= "kill" and actionId ~= "death" then
		return true;
	end
	local resolved = ResolveSoundPath(clip);
	if resolved then
		PlaySoundFile(resolved, db.channel or "Master");
		return true;
	end
	return false;
end

function ns.PlayAction(actionId, count, overrideText, scaleBoost, overrideSpot)
	local entry = NextEntry(actionId);
	if not entry then
		return false;
	end
	return ns.PlayClip(actionId, entry, overrideSpot, count, overrideText, scaleBoost);
end

-- Long streak-song preview in Options > Sounds
local previewHandle, previewClipId;
function ns.PreviewSong(clip)
	local same = clip and clip.id == previewClipId and previewHandle and C_Sound and C_Sound.IsPlaying and C_Sound.IsPlaying(previewHandle);
	if previewHandle then
		StopSound(previewHandle);
	end
	previewHandle, previewClipId = nil, nil;
	if not clip or same then
		return;
	end
	local resolved = ResolveSoundPath(clip);
	if not resolved then
		return;
	end
	local willPlay, handle = PlaySoundFile(resolved, db.channel or "Master");
	if willPlay then
		previewHandle, previewClipId = handle, clip.id;
	end
end

-- Streak hooks for Streak.lua
function ns.IsStreakAllowed()
	if not db or not db.enabled or not db.streakEnabled or not db.crit or Silenced() then
		return false;
	end
	local pack = ns.GetPack(db.pack == ns.MIX and FirstPackId() or db.pack);
	local act = pack and pack.actions and pack.actions.streak;
	return act ~= nil and act.enabled ~= false;
end

function ns.GetStreakConfig()
	local pack = ns.GetPack(db.pack == ns.MIX and FirstPackId() or db.pack);
	return pack and pack.actions and pack.actions.streak, pack and pack.id or FirstPackId();
end

function ns.NextStreakClip()
	return NextEntry("streak");
end

-- Milestones
local function IsMilestone(count, act)
	if not act then
		return false;
	end
	for _, m in ipairs(act.milestones or {}) do
		if count == m then
			return true;
		end
	end
	local step = act.repeatEvery or 0;
	return step > 0 and count > 0 and (count % step == 0);
end

local function PlayMilestone(count)
	local entry = NextEntry("milestone") or NextEntry("crit");
	local packId = entry and entry.packId or (db.pack == ns.MIX and FirstPackId() or db.pack);
	local act = ns.GetAction(packId, "milestone");
	local tpl = (act and act.textTemplate) or "{count} CRITS!";
	local text = tpl:gsub("{count}", ns.FormatCount(count));
	local boost = (act and act.scaleBoost) or 1.4;
	if entry then
		return ns.PlayClip("milestone", entry, "crit", nil, text, boost);
	end
	if db.bubbles and ns.ShowPopup then
		local pos = db.bubblePos.crit or DEFAULT_POS;
		ns.ShowPopup({
			actionId = "milestone",
			packId = packId,
			spot = "crit",
			x = pos.x,
			y = pos.y,
			text = text,
			scaleBoost = boost,
		});
		return true;
	end
	return false;
end

-- Combat reactions
local function PlayCrit(count)
	if not db.crit or Silenced() then
		return;
	end
	local now = GetTime();
	local packId = db.pack == ns.MIX and FirstPackId() or db.pack;
	local milestoneAct = ns.GetAction(packId, "milestone");

	local streakPlaying = ns.TriggerCritStreak and ns.TriggerCritStreak(now) or false;
	if db.milestones and IsMilestone(count, milestoneAct) then
		lastCrit = now;
		lastSmall = now;
		PlayMilestone(count);
		return;
	end
	if streakPlaying then
		lastCrit = now;
		lastSmall = now;
		return;
	end
	if now - lastCrit >= db.critCooldown then
		lastCrit = now;
		lastSmall = now;
		ns.PlayAction("crit", count);
	elseif db.small and now - lastSmall >= SMALL_GAP then
		lastSmall = now;
		ns.PlayAction("small", count);
	end
end

local function OnOwnCrit(amount)
	PlayCrit(CountCrit(amount));
end

local function PlayKill(count)
	local entry = NextEntry("kill");
	local actionId = "kill";
	if not entry then
		entry = NextEntry("crit");
		actionId = "crit";
	end
	if not entry then
		return false;
	end
	local now = GetTime();
	lastCrit = now;
	lastSmall = now;
	return ns.PlayClip(actionId, entry, "kill", count);
end

local function OnOwnKill(crit, amount)
	local count = crit and CountCrit(amount) or nil;
	local packId = db.pack == ns.MIX and FirstPackId() or db.pack;
	local milestoneAct = ns.GetAction(packId, "milestone");
	local milestone = count and db.crit and db.milestones and IsMilestone(count, milestoneAct);
	if db.killingBlow and not Silenced() and not milestone then
		if count and db.crit and ns.TriggerCritStreak then
			ns.TriggerCritStreak(GetTime());
		end
		PlayKill(count);
	elseif count then
		PlayCrit(count);
	end
end

local function OnHurt()
	if not db.hurt or Silenced() then
		return;
	end
	local now = GetTime();
	if now - lastHurt >= db.hurtCooldown then
		lastHurt = now;
		lastCrit = now;
		ns.PlayAction("hurt");
	end
end

local function OnDodge(kind, test)
	local now = GetTime();
	if not test then
		if not db[kind] or Silenced() or now - lastDodge < math.max(db.dodgeCooldown, DODGE_GAP) then
			return false;
		end
	end
	local entry = NextEntry(kind);
	local playedAction = "dodge";
	if not entry then
		if ns.IsStreakActive and ns.IsStreakActive() and not test then
			return false;
		end
		entry = NextEntry("small");
		playedAction = "small";
	end
	if not entry then
		return false;
	end
	lastDodge = now;
	lastSmall = now;
	return ns.PlayClip(playedAction, entry, "tank");
end

local function OnDeath(test)
	if not test and (not db.death or Silenced()) then
		return;
	end
	local entry = NextEntry("death") or NextEntry("hurt");
	if not entry then
		return;
	end
	local function Fire()
		lastHurt = GetTime();
		lastCrit = lastHurt;
		ns.PlayClip("death", entry, "hurt");
	end
	local wait = lastHurt + DEATH_DELAY - GetTime();
	if not test and wait > 0 then
		C_Timer.After(wait, Fire);
	else
		Fire();
	end
end

-- Killing blow crit estimation via recent plain hits per damage school
local function RememberHit(school, amount)
	local list = hitHistory[school];
	if not list then
		list = {};
		hitHistory[school] = list;
	end
	list[#list + 1] = amount;
	if #list > HISTORY_LIMIT then
		table.remove(list, 1);
	end
end

local function LooksLikeCrit(school, amount)
	local list = hitHistory[school];
	if not list or #list < MIN_HISTORY then
		return false;
	end
	local biggest = math.max(unpack(list));
	return biggest > 0 and amount >= biggest * CRIT_FACTOR;
end

-- Player action attribution
local function WasMine(t, onTarget)
	return channeling
		or (t - lastCast >= -SWING_SLACK and t - lastCast <= CAST_WINDOW)
		or (onTarget and t - lastSwing >= -SWING_SLACK and t - lastSwing <= SWING_WINDOW);
end

local function IfMine(t, onTarget, fn, label)
	t = t or GetTime();
	if WasMine(t, onTarget) then
		fn();
		return;
	end
	C_Timer.After(SWING_SLACK, function()
		if WasMine(t, onTarget) then
			fn();
		else
			Debug(("%s ignored (not player): target=%s swing=%+.2f cast=%+.2f"):format(
				label, tostring(onTarget), lastSwing - t, lastCast - t));
		end
	end);
end

local function TargetIsPlayer()
	local same = NotSecret(UnitIsUnit("target", "player"));
	return same and true or false;
end

local function OnKillingBlow(reason)
	local hit = pendingHit;
	pendingHit = nil;
	if not hit then
		return;
	end
	local crit = hit.amount and LooksLikeCrit(hit.school, hit.amount) or false;
	Debug("kill", hit.amount, "school", hit.school, reason, crit and "CRIT" or "");
	IfMine(hit.time, true, function()
		OnOwnKill(crit, hit.amount);
	end, "kill");
end

local function QueueCrit(onTarget, eventKind, flags, amount)
	local key = GetTime() .. ":" .. tostring(eventKind) .. ":" .. tostring(flags) .. ":" .. tostring(amount);
	if pendingCrit and pendingCrit.key == key then
		pendingCrit.onTarget = pendingCrit.onTarget or onTarget;
		return;
	end
	local crit = {
		key = key,
		onTarget = onTarget,
		time = GetTime(),
		amount = eventKind == "WOUND" and amount or nil,
	};
	pendingCrit = crit;
	C_Timer.After(0, function()
		if pendingCrit == crit then
			pendingCrit = nil;
		end
		IfMine(crit.time, crit.onTarget, function()
			OnOwnCrit(crit.amount);
		end, "crit");
	end);
end

local function OnNamePlateCombat(unit, eventKind, flags, amount, school)
	if eventKind ~= "WOUND" or (flags ~= "CRITICAL" and flags ~= "CRUSHING") then
		return;
	end
	if not UnitCanAttack("player", unit) or UnitIsTapDenied(unit) then
		return;
	end
	Debug(unit, eventKind, flags, amount, "school", school);
	QueueCrit(false, eventKind, flags, amount);
end

local function OnUnitCombat(unit, eventKind, flags, amount, school)
	amount = NotSecret(amount);
	if strfind(unit, "^nameplate") then
		OnNamePlateCombat(unit, eventKind, flags, amount, school);
		return;
	elseif unit ~= "player" and unit ~= "target" then
		return;
	elseif unit == "target" and TargetIsPlayer() then
		return;
	end

	if eventKind == "WOUND" and unit == "target" and UnitIsTapDenied(unit) then
		return;
	end

	local isCrit = flags == "CRITICAL" or flags == "CRUSHING";
	if unit == "player" then
		Debug(unit, eventKind, flags, amount);
		if eventKind == "WOUND" then
			local maxHp = NotSecret(UnitHealthMax("player")) or 0;
			if isCrit or (amount and maxHp > 0 and amount >= maxHp * db.hurtPercent / 100) then
				OnHurt();
			end
		elseif eventKind == "HEAL" and isCrit and db.critHeal then
			IfMine(GetTime(), false, function()
				OnOwnCrit(nil);
			end, "heal_crit");
		elseif eventKind == "DODGE" then
			OnDodge("dodge");
		elseif eventKind == "PARRY" then
			OnDodge("parry");
		end
		return;
	end

	if eventKind ~= "WOUND" and (eventKind ~= "HEAL" or not db.critHeal) then
		return;
	end
	if isCrit then
		Debug("target", eventKind, flags, amount);
		QueueCrit(true, eventKind, flags, amount);
		return;
	end
	if eventKind ~= "WOUND" or (amount and amount <= 0) then
		return;
	end

	if pendingHit and pendingHit.amount then
		RememberHit(pendingHit.school, pendingHit.amount);
	end
	local hit = { school = school, amount = amount, time = GetTime() };
	pendingHit = hit;
	if UnitIsDead(unit) then
		OnKillingBlow("dead_now");
		return;
	end
	C_Timer.After(KILL_WINDOW, function()
		if pendingHit ~= hit then
			return;
		end
		if not UnitExists(unit) then
			OnKillingBlow("target_gone");
		elseif UnitIsDead(unit) then
			OnKillingBlow("dead_later");
		else
			pendingHit = nil;
			if amount then
				RememberHit(school, amount);
			end
		end
	end);
end

local function OnSwing(arg1, arg2)
	local swingType = type(arg1) == "number" and arg1 or arg2;
	Debug("swing", swingType);
	if swingType == RANGED_SWING then
		lastCast = GetTime();
	else
		lastSwing = GetTime();
	end
end

local frame = CreateFrame("Frame");

function ns.UpdateEvents()
	if db and db.enabled then
		frame:RegisterEvent("UNIT_COMBAT");
		frame:RegisterEvent("COMBAT_TEXT_UPDATE");
		frame:RegisterEvent("CHAT_MSG_COMBAT_XP_GAIN");
		frame:RegisterEvent("PLAYER_SWING");
		frame:RegisterEvent("PLAYER_DEAD");
		frame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player");
		frame:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player");
		frame:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "player");
	else
		frame:UnregisterEvent("UNIT_COMBAT");
		frame:UnregisterEvent("COMBAT_TEXT_UPDATE");
		frame:UnregisterEvent("CHAT_MSG_COMBAT_XP_GAIN");
		frame:UnregisterEvent("PLAYER_SWING");
		frame:UnregisterEvent("PLAYER_DEAD");
		frame:UnregisterEvent("UNIT_SPELLCAST_SUCCEEDED");
		frame:UnregisterEvent("UNIT_SPELLCAST_CHANNEL_START");
		frame:UnregisterEvent("UNIT_SPELLCAST_CHANNEL_STOP");
		channeling = false;
	end
end

local function InitSavedVariables()
	local svName = META.savedVariables;
	_G[svName] = _G[svName] or {};
	db = _G[svName];

	local defaults = {
		enabled = true,
		crit = true,
		critHeal = false,
		offInParty = false,
		offInRaid = false,
		hurt = true,
		small = true,
		killingBlow = true,
		dodge = true,
		parry = true,
		death = true,
		milestones = true,
		streakEnabled = true,
		bubbles = true,
		bubbleCount = false,
		counter = false,
		counterX = 300,
		counterY = -120,
		critCooldown = 1.5,
		hurtCooldown = 3.0,
		hurtPercent = 25,
		dodgeCooldown = 0,
		volume = AUDIO.defaultVolume or 60,
		channel = AUDIO.channel or "Master",
		pack = FirstPackId(),
		fontOverride = "pack",
		fontScale = 1.0,
		outlineOverride = "pack",
		randomTilt = 12,
		muteNewClips = false,
	};

	for k, v in pairs(defaults) do
		if db[k] == nil then
			db[k] = v;
		end
	end

	db.bubblePos = db.bubblePos or {};
	for _, spot in ipairs(ns.SPOTS) do
		db.bubblePos[spot] = db.bubblePos[spot] or { x = DEFAULT_POS.x, y = DEFAULT_POS.y };
	end

	db.muted = db.muted or {};
	db.mutedDefaults = db.mutedDefaults or {};
	db.groupOff = db.groupOff or {};
	db.tankUse = db.tankUse or {};
	db.critCounts = db.critCounts or {};
	db.bestCrits = db.bestCrits or {};
	db.knownPacks = db.knownPacks or {};

	-- One-time fix for packs whose entire clip set was auto-muted by muteNewClips on update.
	if not db.packMuteFixApplied then
		db.packMuteFixApplied = true;
		db.muteNewClips = false;
		for _, pack in ipairs(M.packs or {}) do
			local total, muted = 0, 0;
			for _, act in pairs(pack.actions or {}) do
				for _, clip in ipairs(act.clips or {}) do
					if clip.enabledByDefault ~= false then
						total = total + 1;
						if db.muted[clip.id] then
							muted = muted + 1;
						end
					end
				end
			end
			if total > 0 and muted == total then
				for _, act in pairs(pack.actions or {}) do
					for _, clip in ipairs(act.clips or {}) do
						if clip.enabledByDefault ~= false then
							db.muted[clip.id] = nil;
						end
					end
				end
			end
		end
	end

	-- Group defaults once per group
	for _, pack in ipairs(M.packs or {}) do
		for _, grp in ipairs(pack.groups or {}) do
			local gkey = pack.id .. ":" .. grp.id;
			if db.groupOff[gkey] == nil then
				db.groupOff[gkey] = (grp.enabledByDefault == false);
			end
		end
	end

	-- Track newly added clips across addon updates (never auto-mute brand-new packs)
	local firstRun = db.knownClips == nil;
	db.knownClips = db.knownClips or {};
	for _, pack in ipairs(M.packs or {}) do
		local isNewPack = not db.knownPacks[pack.id];
		db.knownPacks[pack.id] = true;
		for actionId, act in pairs(pack.actions or {}) do
			for _, clip in ipairs(act.clips or {}) do
				if clip.enabledByDefault == false and not db.mutedDefaults[clip.id] then
					db.mutedDefaults[clip.id] = true;
					db.muted[clip.id] = true;
				end
				if not db.knownClips[clip.id] then
					db.knownClips[clip.id] = true;
					if not firstRun and not isNewPack then
						newClips[clip.id] = true;
						if actionId ~= "small" then
							newCount = newCount + 1;
						end
						if db.muteNewClips then
							db.muted[clip.id] = true;
						end
					end
				end
			end
		end
	end

	-- Snap volume to rendered step when using levels
	local step = AUDIO.volumeStep or 20;
	db.volume = math.min(100, math.max(step, math.floor(db.volume / step + 0.5) * step));

	if db.pack ~= ns.MIX and not packsById[db.pack] then
		db.pack = FirstPackId();
	end

	ns.db = db;
end

-- Dynamic slash command registration from Manifest
local slashUpper = string.upper(META.name or "FOREVERFX");
_G["SLASH_" .. slashUpper .. "1"] = META.slashCommand or "/ffx";
SlashCmdList[slashUpper] = function(msg)
	msg = strlower(strtrim(msg or ""));
	if msg == "debug" then
		debugMode = not debugMode;
		PrintMsg("debug " .. (debugMode and "on" or "off"));
	elseif msg == "crit" or msg == "small" or msg == "hurt" then
		if not ns.PlayAction(msg) then
			PrintMsg("no enabled '" .. msg .. "' clips found.");
		end
	elseif msg == "kill" then
		if not PlayKill() then
			PrintMsg("no enabled 'kill' or fallback clips found.");
		end
	elseif msg == "dodge" or msg == "parry" then
		if not OnDodge(msg, true) then
			PrintMsg("no enabled '" .. msg .. "' clips found.");
		end
	elseif msg == "death" then
		OnDeath(true);
	elseif msg == "milestone" then
		PlayMilestone(1000);
	elseif msg == "move" then
		if ns.StartPlacing then
			ns.StartPlacing();
		end
	elseif msg == "sounds" then
		if ns.ToggleOptions then
			ns.ToggleOptions("sounds");
		end
	elseif msg == "appearance" then
		if ns.ToggleOptions then
			ns.ToggleOptions("appearance");
		end
	elseif strmatch(msg, "^streak") then
		local secs = tonumber(strmatch(msg, "^streak%s+(%d+)$"));
		if not (ns.TestStreak and ns.TestStreak(secs and math.min(secs, 60))) then
			PrintMsg("no streak song available for the active pack.");
		end
	else
		if ns.ToggleOptions then
			ns.ToggleOptions();
		end
	end
end;

frame:RegisterEvent("ADDON_LOADED");
frame:RegisterEvent("PLAYER_LOGIN");
frame:SetScript("OnEvent", function(self, event, arg1, ...)
	if event == "UNIT_COMBAT" then
		OnUnitCombat(arg1, ...);
	elseif event == "COMBAT_TEXT_UPDATE" then
		if HURT_TEXT_EVENTS[arg1] then
			OnHurt();
		end
	elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then
		OnKillingBlow("xp");
	elseif event == "PLAYER_SWING" then
		OnSwing(arg1, ...);
	elseif event == "PLAYER_DEAD" then
		if ns.EndStreak then
			ns.EndStreak();
		end
		OnDeath(false);
	elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
		lastCast = GetTime();
	elseif event == "UNIT_SPELLCAST_CHANNEL_START" then
		channeling = true;
	elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" then
		channeling = false;
		lastCast = GetTime();
	elseif event == "ADDON_LOADED" then
		if arg1 == ADDON_NAME then
			self:UnregisterEvent("ADDON_LOADED");
			InitSavedVariables();
			if ns.RegisterOptionsStub then
				ns.RegisterOptionsStub();
			end
		end
	elseif event == "PLAYER_LOGIN" then
		ns.UpdateEvents();
		if ns.UpdateCounter then
			ns.UpdateCounter();
		end
		if newCount > 0 and db.muteNewClips then
			PrintMsg(("%d new clip%s added and muted. Enable under %s sounds."):format(
				newCount, newCount == 1 and "" or "s", META.slashCommand or "/ffx"));
		end
	end
end);
