-- ForeverFX Streak: configurable crit-streak engine supporting either an
-- animated flipbook sprite or pulsing streak text, looping music, and rainbow glow.

local _, ns = ...;

local CHECK_INTERVAL = 0.25;
local POP_IN = 0.25;
local SHRINK = 0.30;
local KICK = 0.15;
local KICK_DECAY = 6.0;
local FADE_OUT_MS = 300;

local recentCrits = {};
local active = false;
local testing = false;
local extraCrits = 0;
local lastCritTime = 0;
local startTime = 0;
local soundHandle = nil;
local checkTicker = nil;
local testTicker = nil;
local streakFrame = nil;
local currentCfg = nil;
local currentPackId = nil;

local function RainbowColor(hue)
	local h = (hue % 1) * 6;
	local x = 1 - math.abs(h % 2 - 1);
	if h < 1 then return 1, x, 0;
	elseif h < 2 then return x, 1, 0;
	elseif h < 3 then return 0, 1, x;
	elseif h < 4 then return 0, x, 1;
	elseif h < 5 then return x, 0, 1;
	end
	return 1, 0, x;
end

local function TargetScale(cfg)
	local grow = (cfg and cfg.growPerCrit) or 0.1;
	local maxS = (cfg and cfg.maxScale) or 2.2;
	return math.min(maxS, 1.0 + grow * extraCrits);
end

local function OnUpdate(self, elapsed)
	self.age = self.age + elapsed;
	self.kick = self.kick * math.max(0, 1 - KICK_DECAY * elapsed);
	local cfg = currentCfg or {};

	if self.hasFlipbook and self.flipbook then
		local baseFps = cfg.baseFps or self.flipbook.fps or 24;
		local stepFps = cfg.fpsStep or 3;
		local maxFps = cfg.maxFps or 60;
		local fps = math.min(maxFps, baseFps + stepFps * extraCrits);
		self.phase = self.phase + elapsed * fps;
		ns.SetFlipFrame(self.icon, self.flipbook, math.floor(self.phase));
		if self.glowIcon:IsShown() then
			ns.SetFlipFrame(self.glowIcon, self.flipbook, math.floor(self.phase));
		end
	end

	local rainbowAfter = cfg.rainbowAfter or 7.0;
	local rainbowTime = active and (GetTime() - startTime - rainbowAfter) or -1;
	if rainbowTime >= 0 then
		local r, g, b = RainbowColor(rainbowTime * 0.8);
		local alpha = 0.65 * math.min(1.0, rainbowTime / 0.5);
		if self.hasFlipbook then
			self.glowIcon:SetVertexColor(r, g, b, alpha);
			self.glowIcon:Show();
		else
			self.label:SetTextColor(r, g, b);
		end
	else
		self.glowIcon:Hide();
		if not self.hasFlipbook and self.baseColor then
			self.label:SetTextColor(self.baseColor[1], self.baseColor[2], self.baseColor[3]);
		end
	end

	if not self.leaving and not (ns.db and ns.db.bubbles) then
		if self.pivot and self.pivot.rotGroup then
			self.pivot.rotGroup:Stop();
		end
		self:Hide();
		return;
	end

	local scale;
	if self.leaving then
		local t = self.age / SHRINK;
		if t >= 1.0 then
			if self.pivot and self.pivot.rotGroup then
				self.pivot.rotGroup:Stop();
			end
			self:Hide();
			return;
		end
		scale = self.fromScale * (1.0 - t);
		self:SetAlpha(1.0 - t);
	else
		local t = math.min(1.0, self.age / POP_IN);
		local maxS = cfg.maxScale or 2.2;
		scale = math.min(maxS, TargetScale(cfg) * t + self.kick);
		self:SetAlpha(math.min(1.0, t * 2.0));
	end

	scale = math.max(0.01, scale);
	self.currentScale = scale;
	local pos = (ns.db and ns.db.bubblePos and ns.db.bubblePos.crit) or { x = 40, y = 140 };
	self:SetScale(scale);
	self:ClearAllPoints();
	self:SetPoint("CENTER", UIParent, "CENTER", pos.x / scale, pos.y / scale);
end

local function CreateStreakFrame()
	local f = CreateFrame("Frame", nil, UIParent);
	f:SetFrameStrata("HIGH");
	f:SetSize(128, 128);
	f:Hide();

	f.pivot = CreateFrame("Frame", nil, f);
	f.pivot:SetAllPoints();

	f.icon = f.pivot:CreateTexture(nil, "ARTWORK");
	f.icon:SetAllPoints();

	f.glowIcon = f.pivot:CreateTexture(nil, "OVERLAY");
	f.glowIcon:SetAllPoints();
	f.glowIcon:SetBlendMode("ADD");
	f.glowIcon:Hide();

	f.label = f.pivot:CreateFontString(nil, "OVERLAY");
	f.label:SetPoint("CENTER");

	f:SetScript("OnUpdate", OnUpdate);
	return f;
end

local function ShowVisual()
	if not (ns.db and ns.db.bubbles) or not currentCfg then
		return;
	end
	streakFrame = streakFrame or CreateStreakFrame();
	local style = ns.GetStyle(currentPackId, "streak");
	local sprite = currentCfg.sprite or style.icon;
	local flipbook = currentCfg.flipbook or style.flipbook;

	streakFrame.age = 0;
	streakFrame.phase = 0;
	streakFrame.kick = 0;
	streakFrame.leaving = false;
	streakFrame.baseColor = style.color;

	if sprite then
		local sz = style.iconSize or 112;
		streakFrame:SetSize(sz, sz);
		streakFrame.icon:SetTexture(sprite);
		streakFrame.icon:SetVertexColor(1, 1, 1);
		streakFrame.icon:Show();
		streakFrame.glowIcon:SetTexture(sprite);
		streakFrame.glowIcon:Hide();
		streakFrame.label:Hide();
		streakFrame.hasFlipbook = flipbook ~= nil;
		streakFrame.flipbook = flipbook;
		if flipbook then
			ns.SetFlipFrame(streakFrame.icon, flipbook, 0);
		else
			streakFrame.icon:SetTexCoord(0, 1, 0, 1);
		end
	else
		streakFrame:SetSize(280, 72);
		streakFrame.icon:Hide();
		streakFrame.glowIcon:Hide();
		streakFrame.hasFlipbook = false;
		streakFrame.flipbook = nil;
		ns.SafeSetFont(streakFrame.label, style.fontPath, style.fontSize, style.outline);
		streakFrame.label:SetShadowColor(style.shadowColor[1], style.shadowColor[2], style.shadowColor[3], style.shadowColor[4] or 1);
		streakFrame.label:SetShadowOffset(style.shadowOffset[1] or 0, style.shadowOffset[2] or -2);
		streakFrame.label:SetText(currentCfg.text or "CRIT STREAK!");
		streakFrame.label:SetTextColor(style.color[1], style.color[2], style.color[3]);
		streakFrame.label:Show();
	end

	streakFrame:Show();
	if ns.SetFrameAngle and ns.RandomTiltAngle then
		ns.SetFrameAngle(streakFrame.pivot, ns.RandomTiltAngle(0.75), 3600);
	end
end

local function PlayLoopSong()
	local entry = ns.NextStreakClip and ns.NextStreakClip();
	local path = entry and ns.ResolveSoundPath(entry.clip);
	if not path then
		soundHandle = nil;
		return;
	end
	local willPlay, handle = PlaySoundFile(path, (ns.db and ns.db.channel) or "Master");
	soundHandle = willPlay and handle or nil;
end

function ns.EndStreak()
	if not active then
		return;
	end
	active = false;
	testing = false;
	if checkTicker then
		checkTicker:Cancel();
		checkTicker = nil;
	end
	if testTicker then
		testTicker:Cancel();
		testTicker = nil;
	end
	if soundHandle then
		local h = soundHandle;
		soundHandle = nil;
		StopSound(h, FADE_OUT_MS);
	end
	if streakFrame and streakFrame:IsShown() and not streakFrame.leaving then
		streakFrame.leaving = true;
		streakFrame.fromScale = streakFrame.currentScale or TargetScale(currentCfg);
		streakFrame.age = 0;
	end
end

local function CheckStreak()
	local endAfter = (currentCfg and currentCfg.endAfter) or 4.0;
	if GetTime() - lastCritTime > endAfter or not (testing or ns.IsStreakAllowed()) then
		ns.EndStreak();
	elseif soundHandle and C_Sound and C_Sound.IsPlaying and not C_Sound.IsPlaying(soundHandle) then
		PlayLoopSong();
	end
end

local function StartStreak(now, songStarted)
	active = true;
	extraCrits = 0;
	lastCritTime = now;
	startTime = now;
	wipe(recentCrits);
	if not songStarted then
		PlayLoopSong();
	end
	ShowVisual();
	checkTicker = C_Timer.NewTicker(CHECK_INTERVAL, CheckStreak);
end

local function FeedStreak(now)
	extraCrits = extraCrits + 1;
	lastCritTime = now;
	if streakFrame and streakFrame:IsShown() and not streakFrame.leaving then
		streakFrame.kick = KICK;
		if ns.SetFrameAngle and ns.RandomTiltAngle then
			ns.SetFrameAngle(streakFrame.pivot, ns.RandomTiltAngle(0.75), 3600);
		end
	elseif ns.db and ns.db.bubbles then
		ShowVisual();
	end
end

function ns.TriggerCritStreak(now)
	if not ns.IsStreakAllowed() then
		ns.EndStreak();
		return false;
	end
	currentCfg, currentPackId = ns.GetStreakConfig();
	if not currentCfg then
		return false;
	end
	if active then
		FeedStreak(now);
	else
		recentCrits[#recentCrits + 1] = now;
		local win = currentCfg.triggerWindow or 5.0;
		local needed = currentCfg.triggerCrits or 3;
		while recentCrits[1] and (now - recentCrits[1] > win) do
			table.remove(recentCrits, 1);
		end
		if #recentCrits >= needed then
			StartStreak(now, false);
		end
	end
	return active and soundHandle ~= nil;
end

function ns.IsStreakActive()
	return active and soundHandle ~= nil;
end

function ns.TestStreak(seconds)
	currentCfg, currentPackId = ns.GetStreakConfig();
	if not currentCfg then
		return false;
	end
	local now = GetTime();
	if not active then
		PlayLoopSong();
		if not soundHandle then
			return false;
		end
		StartStreak(now, true);
		testing = true;
	else
		FeedStreak(now);
	end
	if seconds and seconds > 0 then
		if testTicker then
			testTicker:Cancel();
		end
		testTicker = C_Timer.NewTicker(1, function()
			if active then
				FeedStreak(GetTime());
			end
		end, math.floor(seconds));
	end
	return true;
end

local events = CreateFrame("Frame");
events:RegisterEvent("SOUNDKIT_FINISHED");
events:RegisterEvent("PLAYER_LOGOUT");
events:SetScript("OnEvent", function(_, event, finishedHandle)
	if event == "PLAYER_LOGOUT" then
		if soundHandle then
			StopSound(soundHandle);
			soundHandle = nil;
		end
	elseif active and soundHandle and finishedHandle == soundHandle then
		PlayLoopSong();
	end
end);
