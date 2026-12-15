-- ForeverFX Options: movable 3-tab configuration window (/ffx) with General,
-- Sounds browser, and Appearance (global font, scale, outline overrides).

local _, ns = ...;
local M = ns.MANIFEST;
local META = M.meta;
local AUDIO = M.audio;

local WIDTH, HEIGHT = 700, 800;
local ROW = 24;
local GOLD = { 1.0, 0.82, 0.0 };
local CHANNELS = { "Master", "SFX", "Dialog", "Ambience" };
local OUTLINES = {
	{ id = "pack", label = "Pack Default" },
	{ id = "NONE", label = "None" },
	{ id = "OUTLINE", label = "Thin Outline" },
	{ id = "THICKOUTLINE", label = "Thick Outline" },
};
local SOUND_TABS = {
	{ kind = "crit", label = "Crits" },
	{ kind = "small", label = "Small" },
	{ kind = "hurt", label = "Hurt" },
	{ kind = "kill", label = "Kills" },
	{ kind = "dodge", label = "Tanking" },
	{ kind = "death", label = "Death" },
	{ kind = "streak", label = "Streak" },
};
local TANK_NEXT = { both = "dodge", dodge = "parry", parry = "both" };
local TANK_LABELS = { both = "Both", dodge = "Dodge", parry = "Parry" };

local window = nil;
local critStatsLabel = nil;

local function Text(parent, template, str)
	local fs = parent:CreateFontString(nil, "ARTWORK", template or "GameFontHighlightSmall");
	fs:SetJustifyH("LEFT");
	if str then
		fs:SetText(str);
	end
	return fs;
end

local function Tooltip(frame, title, body)
	if not body then
		return;
	end
	frame:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT");
		GameTooltip:SetText(title, 1, 1, 1);
		GameTooltip:AddLine(body, nil, nil, nil, true);
		GameTooltip:Show();
	end);
	frame:HookScript("OnLeave", GameTooltip_Hide);
end

local function Button(parent, label, width, onClick)
	local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate");
	btn:SetSize(width, 22);
	btn:SetText(label);
	btn:SetScript("OnClick", onClick);
	return btn;
end

local function Heading(parent, title, y)
	local fs = Text(parent, "GameFontNormal", title);
	fs:SetPoint("TOPLEFT", 4, y);
	local rule = parent:CreateTexture(nil, "ARTWORK");
	rule:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.28);
	rule:SetHeight(1);
	rule:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -3);
	if parent.ruleEnd then
		rule:SetPoint("RIGHT", parent, "LEFT", parent.ruleEnd, 0);
	else
		rule:SetPoint("RIGHT", parent, "RIGHT", -4, 0);
	end
	return y - 24;
end

local function Check(parent, key, label, tip, y, onChange)
	local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate");
	cb:SetSize(24, 24);
	cb:SetPoint("TOPLEFT", 8, y);
	cb.Label = Text(parent, "GameFontHighlight", label);
	cb.Label:SetPoint("LEFT", cb, "RIGHT", 2, 0);
	cb:SetHitRectInsets(0, -(cb.Label:GetStringWidth() + 4), 0, 0);
	cb:SetScript("OnClick", function(self)
		ns.db[key] = self:GetChecked() and true or false;
		if onChange then
			onChange();
		end
		if parent.preview then
			parent.preview:Refresh();
		end
	end);
	Tooltip(cb, label, tip);
	cb:HookScript("OnEnter", function()
		if parent.preview then
			parent.preview:Highlight(key);
		end
	end);
	cb:HookScript("OnLeave", function()
		if parent.preview then
			parent.preview:Highlight(nil);
		end
	end);
	function cb:Refresh()
		self:SetChecked(ns.db[key]);
	end
	return cb, y - ROW - 2;
end

local function Slider(parent, key, label, tip, low, high, step, fmt, y, onChange)
	local caption = Text(parent, "GameFontHighlight", label);
	caption:SetPoint("TOPLEFT", 14, y - 4);
	local sl = CreateFrame("Slider", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil);
	sl:SetSize(195, 17);
	sl:SetPoint("TOPLEFT", 220, y - 2);
	sl:SetOrientation("HORIZONTAL");
	sl:SetMinMaxValues(low, high);
	sl:SetValueStep(step);
	sl:SetObeyStepOnDrag(true);
	sl:EnableMouse(true);
	if sl.SetBackdrop then
		sl:SetBackdrop({
			bgFile = "Interface\\Buttons\\UI-SliderBar-Background",
			edgeFile = "Interface\\Buttons\\UI-SliderBar-Border",
			tile = true, tileSize = 8, edgeSize = 8,
			insets = { left = 3, right = 3, top = 6, bottom = 6 },
		});
	end
	sl:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal");
	local val = Text(parent, "GameFontHighlightSmall");
	val:SetPoint("LEFT", sl, "RIGHT", 10, 0);

	local function Snap(v)
		return math.max(low, math.min(high, math.floor(v / step + 0.5) * step));
	end
	sl:SetScript("OnValueChanged", function(self, v)
		v = Snap(v);
		val:SetText(fmt:format(v));
		if not self.setting then
			ns.db[key] = v;
			if onChange then
				onChange(v);
			end
		end
	end);
	Tooltip(sl, label, tip);
	function sl:Refresh()
		self.setting = true;
		self:SetValue(ns.db[key]);
		val:SetText(fmt:format(ns.db[key]));
		self.setting = nil;
	end
	return sl, y - ROW - 6;
end

local resetPopupName = string.upper(META.name or "FOREVERFX") .. "_RESET_CRITS";
StaticPopupDialogs[resetPopupName] = {
	text = "Reset this character's crit counter to 0?",
	button1 = YES,
	button2 = NO,
	OnAccept = function()
		ns.ResetCrits();
	end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
};

function ns.RefreshCritCount()
	if not critStatsLabel or not ns.db then
		return;
	end
	local session, total, sessionBest, totalBest = ns.CritCounts();
	local txt = ("Session: %s   Total: %s"):format(ns.FormatCount(session), ns.FormatCount(total));
	if totalBest then
		txt = txt .. ("   Best: %s"):format(ns.FormatCount(totalBest));
	elseif sessionBest then
		txt = txt .. ("   Best: %s"):format(ns.FormatCount(sessionBest));
	end
	critStatsLabel:SetText(txt);
end

-- General Tab ---------------------------------------------------------------

local function BuildGeneral(panel)
	panel.ruleEnd = 478;
	panel.preview = ns.CreatePreview(panel);
	panel.preview:SetPoint("TOPRIGHT", -4, -6);
	panel:HookScript("OnHide", function()
		panel.preview:Highlight(nil);
	end);

	local controls = { panel.preview };
	local function Add(ctrl, y)
		if ctrl then
			controls[#controls + 1] = ctrl;
		end
		return y;
	end

	local function Pair(left, right, nextY, y0)
		right:ClearAllPoints();
		right:SetPoint("TOPLEFT", 228, y0);
		Add(left);
		return Add(right, nextY);
	end

	local y = -4;
	y = Heading(panel, META.title .. " Settings", y);
	y = Add(Check(panel, "enabled", "Enable " .. META.title, "Master switch for all combat sounds and floating text.", y, ns.UpdateEvents));

	local inParty, nextY = Check(panel, "offInParty", "Off in party", "Silence combat triggers while in a party.", y);
	local inRaid = Check(panel, "offInRaid", "Off in raid", "Silence combat triggers while in a raid.", y);
	y = Pair(inParty, inRaid, nextY, y);

	if AUDIO.hasLevels then
		local step = AUDIO.volumeStep or 20;
		y = Add(Slider(panel, "volume", "Sound volume", "Volume level for pre-rendered normalized clips.", step, 100, step, "%d%%", y));
	end

	-- Sound channel selector
	local chLabel = Text(panel, "GameFontHighlight", "Sound channel");
	chLabel:SetPoint("TOPLEFT", 14, y - 4);
	local chButtons = {};
	local chGroup = { Refresh = function()
		for _, b in ipairs(chButtons) do
			local on = b.ch == ns.db.channel;
			b:SetEnabled(not on);
			local fs = b:GetFontString();
			if fs then
				fs:SetTextColor(1, on and 1 or GOLD[2], on and 1 or GOLD[3]);
			end
		end
	end };
	for i, ch in ipairs(CHANNELS) do
		local b = Button(panel, ch, 62, function()
			ns.db.channel = ch;
			panel.Refresh();
		end);
		b.ch = ch;
		b:SetPoint("TOPLEFT", 150 + (i - 1) * 66, y - 1);
		chButtons[i] = b;
	end
	controls[#controls + 1] = chGroup;
	y = y - ROW - 6;

	-- Sound pack selector
	local packs = M.packs or {};
	if #packs > 1 then
		local pLabel = Text(panel, "GameFontHighlight", "Theme / Pack");
		pLabel:SetPoint("TOPLEFT", 14, y - 4);
		local choices = {};
		for _, p in ipairs(packs) do
			choices[#choices + 1] = p;
		end
		choices[#choices + 1] = { id = ns.MIX, label = "Mix", description = "Randomize across all packs marked includeInMix." };

		local pButtons = {};
		local pGroup = { Refresh = function()
			for _, b in ipairs(pButtons) do
				local on = b.packId == ns.db.pack;
				b:SetEnabled(not on);
				local fs = b:GetFontString();
				if fs then
					fs:SetTextColor(1, on and 1 or GOLD[2], on and 1 or GOLD[3]);
				end
			end
		end };
		local perRow = 5;
		local bw = #choices > 4 and 62 or (#choices == 4 and 76 or 82);
		for i, p in ipairs(choices) do
			local col = (i - 1) % perRow;
			local row = math.floor((i - 1) / perRow);
			local b = Button(panel, p.label, bw, function()
				ns.SetPack(p.id);
				panel.Refresh();
				panel.preview:Refresh();
				if ns.UpdateCounter then ns.UpdateCounter(); end
				if ns.RefreshPlacing then ns.RefreshPlacing(); end
			end);
			b.packId = p.id;
			if bw <= 64 then
				b:SetNormalFontObject("GameFontNormalSmall");
				b:SetHighlightFontObject("GameFontHighlightSmall");
				b:SetDisabledFontObject("GameFontDisableSmall");
			end
			b:SetPoint("TOPLEFT", 150 + col * (bw + 4), y - 1 - row * (ROW + 4));
			Tooltip(b, p.label, p.description);
			pButtons[i] = b;
		end
		controls[#controls + 1] = pGroup;
		local numRows = math.ceil(#choices / perRow);
		y = y - numRows * (ROW + 4) - 2;
	end

	-- Quick test buttons
	local testCrit = Button(panel, "Test Crit", 78, function() ns.PlayAction("crit"); end);
	testCrit:SetPoint("TOPLEFT", 150, y - 1);
	local testHurt = Button(panel, "Test Hurt", 78, function() ns.PlayAction("hurt"); end);
	testHurt:SetPoint("LEFT", testCrit, "RIGHT", 4, 0);
	local testKill = Button(panel, "Test Kill", 78, function() ns.PlayAction("kill"); end);
	testKill:SetPoint("LEFT", testHurt, "RIGHT", 4, 0);
	local testDodge = Button(panel, "Test Dodge", 82, function() ns.PlayAction("dodge"); end);
	testDodge:SetPoint("LEFT", testKill, "RIGHT", 4, 0);
	y = y - ROW - 12;

	y = Heading(panel, "Combat Triggers", y);
	local cCrit, ny1 = Check(panel, "crit", "On my crits", "Play sound & text when you land a critical strike.", y);
	local cStreak = Check(panel, "streakEnabled", "Crit streak mode", "Rapid crits trigger looping streak music & visuals.", y, function()
		if not ns.db.streakEnabled and ns.EndStreak then ns.EndStreak(); end
	end);
	y = Pair(cCrit, cStreak, ny1, y);

	local cHeal, ny2 = Check(panel, "critHeal", "On crit heals", "Also trigger on your critical heals.", y);
	local cMile = Check(panel, "milestones", "Milestone cheers", "Special cheer at configured crit milestones (100, 500, 1000...).", y);
	y = Pair(cHeal, cMile, ny2, y);

	local cSmall, ny3 = Check(panel, "small", "Small rapid crits", "Play lighter clips between full crit cooldowns.", y);
	local cKill = Check(panel, "killingBlow", "On killing blows", "Play a finisher clip when your hit kills your target.", y);
	y = Pair(cSmall, cKill, ny3, y);

	local cHurt, ny4 = Check(panel, "hurt", "When hit hard", "Play when you are crit or take a large hit.", y);
	local cDeath = Check(panel, "death", "On player death", "Play a death clip when you die.", y);
	y = Pair(cHurt, cDeath, ny4, y);

	local cDodge, ny5 = Check(panel, "dodge", "On dodge", "Play when you dodge an attack.", y);
	local cParry = Check(panel, "parry", "On parry", "Play when you parry an attack.", y);
	y = Pair(cDodge, cParry, ny5, y);

	y = Add(Slider(panel, "critCooldown", "Crit cooldown", "Minimum seconds between full crit clips.", 0, 30, 0.5, "%.1f s", y));
	y = Add(Slider(panel, "hurtCooldown", "Hurt cooldown", "Minimum seconds between hurt clips.", 0, 30, 0.5, "%.1f s", y));
	y = Add(Slider(panel, "hurtPercent", "Big hit threshold", "Trigger hurt when a hit deals at least this % of max HP.", 5, 80, 5, "%d%%", y));
	y = Add(Slider(panel, "dodgeCooldown", "Tanking cooldown", "Minimum seconds between dodge/parry clips (0 = every hit).", 0, 15, 0.5, "%.1f s", y));

	y = y - 4;
	y = Heading(panel, "Display & Counter", y);
	local cBub, ny6 = Check(panel, "bubbles", "Floating text / icons", "Show animated floating captions or icons over your character.", y);
	local cBubCnt = Check(panel, "bubbleCount", "Show #count under text", "Display your total crit number beneath floating crit text.", y);
	y = Pair(cBub, cBubCnt, ny6, y);

	y = Add(Check(panel, "counter", "On-screen crit counter", "Show a draggable crit counter box on your screen.", y, function()
		if ns.UpdateCounter then ns.UpdateCounter(); end
	end));

	critStatsLabel = Text(panel, "GameFontHighlightSmall");
	critStatsLabel:SetPoint("TOPLEFT", 14, y - 2);
	y = y - 22;

	local moveBtn = Button(panel, "Move Texts", 104, function()
		if ns.StartPlacing then ns.StartPlacing(); end
	end);
	moveBtn:SetPoint("TOPLEFT", 12, y);
	local resetPosBtn = Button(panel, "Reset Positions", 116, function()
		ns.ResetPositions();
	end);
	resetPosBtn:SetPoint("LEFT", moveBtn, "RIGHT", 8, 0);
	local resetCritBtn = Button(panel, "Reset Crits", 100, function()
		StaticPopup_Show(resetPopupName);
	end);
	resetCritBtn:SetPoint("LEFT", resetPosBtn, "RIGHT", 8, 0);

	function panel.Refresh()
		for _, c in ipairs(controls) do
			c:Refresh();
		end
		ns.RefreshCritCount();
	end
end

-- Sounds Tab ----------------------------------------------------------------

local function BuildSounds(panel)
	local currentKind = "crit";
	local rows = {};
	local currentEntries = {};

	local tabs = {};
	for i, def in ipairs(SOUND_TABS) do
		local b = Button(panel, def.label, 86, function()
			currentKind = def.kind;
			panel.Refresh();
		end);
		b.kind = def.kind;
		b:SetPoint("TOPLEFT", 4 + (i - 1) * 90, -2);
		tabs[i] = b;
	end

	local countText = Text(panel, "GameFontNormal");
	countText:SetPoint("TOPLEFT", 8, -34);

	local function SetAll(enabled)
		local packsSeen = {};
		for _, item in ipairs(currentEntries) do
			ns.SetClipEnabled(currentKind, item.clip.id, enabled);
			if item.clip.group then
				packsSeen[item.packId .. ":" .. item.clip.group] = { packId = item.packId, groupId = item.clip.group };
			end
		end
		for _, g in pairs(packsSeen) do
			ns.SetGroupEnabled(g.packId, g.groupId, enabled);
		end
		panel.Refresh();
	end

	local allOff = Button(panel, "All Off", 76, function() SetAll(false); end);
	allOff:SetPoint("TOPRIGHT", -4, -30);
	local allOn = Button(panel, "All On", 76, function() SetAll(true); end);
	allOn:SetPoint("RIGHT", allOff, "LEFT", -6, 0);

	local muteNewCb = Check(panel, "muteNewClips", "New clips start muted",
		"Clips added in future updates start unchecked so your custom mix stays intact.", -52);

	local scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate");
	scroll:SetPoint("TOPLEFT", 0, -78);
	scroll:SetPoint("BOTTOMRIGHT", -26, 0);
	local content = CreateFrame("Frame", nil, scroll);
	content:SetSize(WIDTH - 56, 1);
	scroll:SetScrollChild(content);

	local function GetRow(i)
		if rows[i] then
			return rows[i];
		end
		local r = CreateFrame("Frame", nil, content);
		r:SetHeight(ROW);
		r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW);
		r:SetPoint("RIGHT", content, "RIGHT");
		if i % 2 == 0 then
			local stripe = r:CreateTexture(nil, "BACKGROUND");
			stripe:SetAllPoints();
			stripe:SetColorTexture(1, 1, 1, 0.04);
		end

		r.check = CreateFrame("CheckButton", nil, r, "UICheckButtonTemplate");
		r.check:SetSize(24, 24);
		r.check:SetPoint("LEFT", 4, 0);
		r.check:SetScript("OnClick", function(self)
			local checked = self:GetChecked() and true or false;
			if r.groupInfo then
				ns.SetGroupEnabled(r.groupInfo.packId, r.groupInfo.id, checked);
			elseif r.entry then
				ns.SetClipEnabled(currentKind, r.entry.clip.id, checked);
			end
			panel.Refresh();
		end);

		r.play = CreateFrame("Button", nil, r);
		r.play:SetSize(20, 20);
		r.play:SetPoint("LEFT", r.check, "RIGHT", 4, 0);
		r.play:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up");
		r.play:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Down");
		r.play:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD");
		r.play:SetScript("OnClick", function()
			if not r.entry then
				return;
			end
			if currentKind == "streak" then
				ns.PreviewSong(r.entry.clip);
			else
				ns.PlayClip(currentKind, r.entry);
			end
		end);

		r.use = Button(r, "", 64, function()
			if r.entry then
				local cur = ns.GetTankUse(r.entry.clip);
				ns.SetTankUse(r.entry.clip.id, TANK_NEXT[cur] or "both");
				panel.Refresh();
			end
		end);
		r.use:SetHeight(18);
		r.use:SetPoint("RIGHT", r, "RIGHT", -6, 0);

		r.captionText = Text(r, "GameFontDisableSmall");
		r.captionText:SetPoint("RIGHT", r, "RIGHT", -76, 0);

		r.label = Text(r, "GameFontHighlight");
		r.label:SetPoint("LEFT", r.play, "RIGHT", 6, 0);
		r.label:SetPoint("RIGHT", r, "RIGHT", -160, 0);
		r.label:SetWordWrap(false);

		rows[i] = r;
		return r;
	end

	function panel.Refresh()
		muteNewCb:Refresh();
		for _, b in ipairs(tabs) do
			local on = b.kind == currentKind;
			b:SetEnabled(not on);
			local fs = b:GetFontString();
			if fs then
				fs:SetTextColor(1, on and 1 or GOLD[2], on and 1 or GOLD[3]);
			end
		end

		currentEntries = ns.GetClips(currentKind);
		local display = {};
		local grouped = {};
		local groupOrder = {};

		for _, entry in ipairs(currentEntries) do
			local gid = entry.clip.group;
			if gid then
				local gkey = entry.packId .. ":" .. gid;
				if not grouped[gkey] then
					grouped[gkey] = { packId = entry.packId, packLabel = entry.packLabel, groupId = gid, items = {} };
					groupOrder[#groupOrder + 1] = gkey;
				end
				grouped[gkey].items[#grouped[gkey].items + 1] = entry;
			else
				display[#display + 1] = { entry = entry };
			end
		end

		for _, gkey in ipairs(groupOrder) do
			local bucket = grouped[gkey];
			local pack = ns.GetPack(bucket.packId);
			local gLabel = bucket.groupId;
			local gTip = nil;
			for _, g in ipairs((pack and pack.groups) or {}) do
				if g.id == bucket.groupId then
					gLabel = g.label or g.id;
					gTip = g.tip;
					break;
				end
			end
			if ns.db.pack == ns.MIX then
				gLabel = bucket.packLabel .. " - " .. gLabel;
			end
			display[#display + 1] = { groupInfo = { packId = bucket.packId, id = bucket.groupId, label = gLabel, tip = gTip } };
			for _, item in ipairs(bucket.items) do
				display[#display + 1] = { entry = item };
			end
		end

		local enabledCount = 0;
		for _, item in ipairs(currentEntries) do
			if ns.IsClipEnabled(item.clip) and ns.IsGroupEnabled(item.packId, item.clip.group) then
				enabledCount = enabledCount + 1;
			end
		end
		countText:SetText(("%d / %d clips enabled"):format(enabledCount, #currentEntries));

		for _, r in ipairs(rows) do
			r:Hide();
		end
		for i, item in ipairs(display) do
			local r = GetRow(i);
			r:Show();
			if item.groupInfo then
				r.groupInfo = item.groupInfo;
				r.entry = nil;
				r.play:Hide();
				r.use:Hide();
				r.captionText:SetText("");
				r.check:SetChecked(ns.IsGroupEnabled(item.groupInfo.packId, item.groupInfo.id));
				r.label:SetFontObject("GameFontNormal");
				r.label:SetText(item.groupInfo.label);
			else
				local e = item.entry;
				r.groupInfo = nil;
				r.entry = e;
				r.play:Show();
				r.check:SetChecked(ns.IsClipEnabled(e.clip));
				r.label:SetFontObject("GameFontHighlight");
				local title = e.clip.label or e.clip.file;
				if ns.db.pack == ns.MIX then
					title = "[" .. e.packLabel .. "] " .. title;
				end
				if ns.IsNewClip(e.clip.id) then
					title = title .. "  |cff00ff99NEW|r";
				end
				r.label:SetText(title);
				if e.clip.caption then
					r.captionText:SetText('"' .. e.clip.caption .. '"');
				else
					r.captionText:SetText("");
				end
				if currentKind == "dodge" then
					r.use:SetText(TANK_LABELS[ns.GetTankUse(e.clip)] or "Both");
					r.use:Show();
				else
					r.use:Hide();
				end
			end
		end
		content:SetHeight(math.max(1, #display * ROW));
	end
end

-- Appearance Tab ------------------------------------------------------------

local function BuildAppearance(panel)
	local controls = {};
	local y = -4;
	y = Heading(panel, "Global Font & Style Overrides", y);

	local info = Text(panel, "GameFontHighlightSmall",
		"Override the font, text size, or outline across all packs. Leave on 'Pack Default' to use each pack's JSON settings.");
	info:SetPoint("TOPLEFT", 12, y);
	info:SetWidth(WIDTH - 60);
	y = y - 34;

	-- Font selector list
	y = Heading(panel, "Font Family", y);
	local fontChoices = { { id = "pack", label = "Pack Default (per-action JSON)", path = nil } };
	for _, f in ipairs(M.fonts or {}) do
		fontChoices[#fontChoices + 1] = f;
	end

	local fontButtons = {};
	local fontGroup = { Refresh = function()
		for _, b in ipairs(fontButtons) do
			local on = b.fontId == ns.db.fontOverride;
			b:SetEnabled(not on);
			local fs = b:GetFontString();
			if fs then
				fs:SetTextColor(1, on and 1 or GOLD[2], on and 1 or GOLD[3]);
			end
		end
	end };

	for i, f in ipairs(fontChoices) do
		local col = (i - 1) % 2;
		local rowIdx = math.floor((i - 1) / 2);
		local b = Button(panel, f.label, 280, function()
			ns.db.fontOverride = f.id;
			panel.Refresh();
			if ns.UpdateCounter then ns.UpdateCounter(); end
			if ns.RefreshPlacing then ns.RefreshPlacing(); end
		end);
		b.fontId = f.id;
		b:SetPoint("TOPLEFT", 12 + col * 292, y - rowIdx * 28);
		if f.path then
			b.sample = Text(panel, "GameFontHighlightSmall");
			ns.SafeSetFont(b.sample, f.path, 12, "OUTLINE");
			b.sample:SetText("Abc 123");
			b.sample:SetPoint("RIGHT", b, "RIGHT", -8, 0);
		end
		fontButtons[i] = b;
	end
	controls[#controls + 1] = fontGroup;
	local fontRows = math.ceil(#fontChoices / 2);
	y = y - fontRows * 28 - 14;

	y = Heading(panel, "Text Size & Outline", y);
	local scaleSlider, afterScale = Slider(panel, "fontScale", "Global font scale",
		"Multiply all floating text sizes by this factor.", 0.5, 2.0, 0.05, "%.2fx", y, function()
			if ns.RefreshPlacing then ns.RefreshPlacing(); end
		end);
	controls[#controls + 1] = scaleSlider;
	y = afterScale - 4;

	local tiltSlider, afterTilt = Slider(panel, "randomTilt", "Random tilt angle",
		"Tilt floating text and images at a random angle up to +/- this many degrees (0 = straight).",
		0, 35, 1, "%d deg", y);
	controls[#controls + 1] = tiltSlider;
	y = afterTilt - 8;

	local outLabel = Text(panel, "GameFontHighlight", "Outline style");
	outLabel:SetPoint("TOPLEFT", 14, y - 4);
	local outButtons = {};
	local outGroup = { Refresh = function()
		for _, b in ipairs(outButtons) do
			local on = b.outlineId == ns.db.outlineOverride;
			b:SetEnabled(not on);
			local fs = b:GetFontString();
			if fs then
				fs:SetTextColor(1, on and 1 or GOLD[2], on and 1 or GOLD[3]);
			end
		end
	end };
	for i, o in ipairs(OUTLINES) do
		local b = Button(panel, o.label, 110, function()
			ns.db.outlineOverride = o.id;
			panel.Refresh();
			if ns.RefreshPlacing then ns.RefreshPlacing(); end
		end);
		b.outlineId = o.id;
		b:SetPoint("TOPLEFT", 150 + (i - 1) * 116, y - 1);
		outButtons[i] = b;
	end
	controls[#controls + 1] = outGroup;
	y = y - 44;

	local previewBtn = Button(panel, "Test Floating Popup", 160, function()
		ns.PlayAction("crit", 128);
	end);
	previewBtn:SetPoint("TOPLEFT", 12, y);

	local resetAppBtn = Button(panel, "Reset Appearance", 140, function()
		ns.db.fontOverride = "pack";
		ns.db.fontScale = 1.0;
		ns.db.outlineOverride = "pack";
		ns.db.randomTilt = 12;
		panel.Refresh();
		if ns.UpdateCounter then ns.UpdateCounter(); end
		if ns.RefreshPlacing then ns.RefreshPlacing(); end
	end);
	resetAppBtn:SetPoint("LEFT", previewBtn, "RIGHT", 10, 0);

	function panel.Refresh()
		for _, c in ipairs(controls) do
			c:Refresh();
		end
	end
end

-- Window & Navigation -------------------------------------------------------

local function SelectTab(key)
	window.selected = key;
	for _, tab in ipairs(window.tabs) do
		local active = tab.key == key;
		if tab.isTopTab and PanelTemplates_SelectTab and PanelTemplates_DeselectTab then
			if active then
				PanelTemplates_SelectTab(tab);
			else
				PanelTemplates_DeselectTab(tab);
			end
		else
			tab:SetEnabled(not active);
		end
		if window.panels[tab.key] then
			window.panels[tab.key]:SetShown(active);
		end
	end
	local p = window.panels[key];
	if p and p.Refresh then
		p.Refresh();
	end
end

local function BuildWindow()
	local frameName = (META.name or "ForeverFX") .. "OptionsFrame";
	window = CreateFrame("Frame", frameName, UIParent, "ButtonFrameTemplate");
	window:SetSize(WIDTH, HEIGHT);
	window:SetPoint("CENTER");
	window:SetFrameStrata("DIALOG");
	window:SetToplevel(true);
	window:SetClampedToScreen(true);
	window:SetMovable(true);
	window:EnableMouse(true);
	window:RegisterForDrag("LeftButton");
	window:SetScript("OnDragStart", window.StartMoving);
	window:SetScript("OnDragStop", window.StopMovingOrSizing);
	window:Hide();

	tinsert(UISpecialFrames, frameName);

	if window.CloseButton then
		window.CloseButton:SetScript("OnClick", function()
			window:Hide();
		end);
	end
	if ButtonFrameTemplate_HidePortrait then
		ButtonFrameTemplate_HidePortrait(window);
	end
	if ButtonFrameTemplate_HideButtonBar then
		ButtonFrameTemplate_HideButtonBar(window);
	end
	if window.Inset then
		window.Inset:Hide();
	end
	if window.SetTitle then
		window:SetTitle(META.title);
	elseif window.TitleText then
		window.TitleText:SetText(META.title);
	end

	local body = CreateFrame("Frame", nil, window);
	body:SetPoint("TOPLEFT", 14, -62);
	body:SetPoint("BOTTOMRIGHT", -12, 12);

	window.panels = {};
	window.tabs = {};
	local defs = {
		{ key = "general", label = "General", build = BuildGeneral },
		{ key = "sounds", label = "Sounds", build = BuildSounds },
		{ key = "appearance", label = "Appearance", build = BuildAppearance },
	};

	for i, def in ipairs(defs) do
		local p = CreateFrame("Frame", nil, body);
		p:SetAllPoints();
		p:Hide();
		def.build(p);
		window.panels[def.key] = p;

		local ok, tab = pcall(CreateFrame, "Button", frameName .. "Tab" .. i, window, "PanelTopTabButtonTemplate");
		if ok and tab then
			tab.isTopTab = true;
			tab:SetID(i);
			tab:SetText(def.label);
			if PanelTemplates_TabResize then
				PanelTemplates_TabResize(tab, 15, nil, 75);
			end
		else
			tab = Button(window, def.label, 96);
		end
		tab.key = def.key;
		tab:SetScript("OnClick", function(self)
			SelectTab(self.key);
		end);
		if i == 1 then
			tab:SetPoint("BOTTOMLEFT", window, "TOPLEFT", 12, -54);
		else
			tab:SetPoint("BOTTOMLEFT", window.tabs[i - 1], "BOTTOMRIGHT", 4, 0);
		end
		window.tabs[i] = tab;
	end

	window:SetScript("OnShow", function(self)
		SelectTab(self.selected or "general");
	end);
	window:SetScript("OnHide", function()
		if ns.PreviewSong then
			ns.PreviewSong(nil);
		end
	end);
end

function ns.ToggleOptions(key)
	if not window then
		BuildWindow();
	end
	if window:IsShown() and (not key or key == window.selected) then
		window:Hide();
		return;
	end
	window.selected = key or window.selected or "general";
	if window:IsShown() then
		SelectTab(window.selected);
	else
		window:Show();
	end
end

function ns.ShowOptions(key)
	if not (window and window:IsShown()) then
		ns.ToggleOptions(key);
	end
end

function ns.HideOptions()
	if window and window:IsShown() then
		window:Hide();
		return true;
	end
	return false;
end

function ns.RegisterOptionsStub()
	local panel = CreateFrame("Frame");
	panel.name = META.title;
	local title = Text(panel, "GameFontHighlightHuge", META.title);
	title:SetPoint("TOPLEFT", 12, -20);
	local cmd = META.slashCommand or "/ffx";
	local about = Text(panel, "GameFontHighlight",
		META.title .. " uses its own options window. Type " .. cmd .. " or click below to open it.");
	about:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -12);
	about:SetPoint("RIGHT", -20, 0);

	local open = Button(panel, "Open " .. META.title, 160, function()
		ns.ToggleOptions("general");
	end);
	open:SetPoint("TOPLEFT", about, "BOTTOMLEFT", 0, -14);

	if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
		local cat = Settings.RegisterCanvasLayoutCategory(panel, META.title);
		Settings.RegisterAddOnCategory(cat);
		return cat;
	elseif InterfaceOptions_AddCategory then
		InterfaceOptions_AddCategory(panel);
	end
end
