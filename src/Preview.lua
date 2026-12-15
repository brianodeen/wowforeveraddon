-- ForeverFX Preview: interactive live preview inside Options > General.

local _, ns = ...;

local WIDTH, HEIGHT = 180, 310;
local OFF_ALPHA = 0.25;
local DIM_ALPHA = 0.45;
local POP_DURATION = 0.22;
local SHIFT_X = -14;
local MAX_TEXT_W = 122;

local PARTS = {
	{ key = "bubbles", needs = { "crit" }, y = -54, size = 22, action = "crit", iconSize = 36 },
	{ key = "bubbleCount", needs = { "crit", "bubbles" }, y = -82, size = 12, action = "crit" },
	{ key = "small", needs = { "crit", "bubbles" }, y = -114, size = 15, action = "small", iconSize = 24 },
	{ key = "hurt", needs = { "bubbles" }, y = -152, size = 20, action = "hurt", iconSize = 36 },
	{ key = "milestones", needs = { "crit", "bubbles" }, y = -194, size = 15, action = "milestone" },
	{ key = "counter", needs = {}, y = -252, shift = 0 },
};

local function SetPartPoint(preview, part, scale)
	part:ClearAllPoints();
	part:SetPoint("CENTER", preview, "TOP", (part.def.shift or SHIFT_X) / scale, part.def.y / scale);
end

local function FitText(fs, text, fontPath, size, outline, maxW)
	ns.SafeSetFont(fs, fontPath, size, outline);
	fs:SetText(text or "");
	local w = fs:GetStringWidth();
	if w and w > maxW and w > 0 then
		ns.SafeSetFont(fs, fontPath, math.max(8, math.floor(size * maxW / w)), outline);
	end
end

local function ActivePackId()
	local p = ns.db and ns.db.pack;
	if p == ns.MIX or not p then
		return ns.MANIFEST.packs and ns.MANIFEST.packs[1] and ns.MANIFEST.packs[1].id or "default";
	end
	return p;
end

local function CreatePart(preview, def)
	local part = CreateFrame("Frame", nil, preview);
	part.def = def;
	part:SetSize(WIDTH, 32);
	SetPartPoint(preview, part, 1.0);

	if def.key == "counter" then
		part.bg = part:CreateTexture(nil, "BACKGROUND");
		part.bg:SetAllPoints();
		part.bg:SetColorTexture(0, 0, 0, 0.55);

		part.main = part:CreateFontString(nil, "OVERLAY");
		part.main:SetFont("Fonts\\FRIZQT__.TTF", 14, "OUTLINE");
		part.main:SetPoint("TOP", 0, -5);

		part.sub = part:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall");
		part.sub:SetPoint("TOP", part.main, "BOTTOM", 0, -2);
		part.subFont = { part.sub:GetFont() };
	else
		part.text = part:CreateFontString(nil, "OVERLAY");
		part.text:SetFont("Fonts\\FRIZQT__.TTF", def.size or 16, "OUTLINE");
		part.text:SetPoint("CENTER");
		if def.iconSize then
			part.icon = part:CreateTexture(nil, "OVERLAY");
			part.icon:SetSize(def.iconSize, def.iconSize);
			part.icon:SetPoint("CENTER");
		end
		if def.key == "bubbles" then
			part.accent = part:CreateTexture(nil, "OVERLAY");
			part.accent:SetSize(16, 16);
			part.accent:SetPoint("LEFT", part.text, "RIGHT", 4, 6);
		end
	end

	part.off = preview:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall");
	part.off:SetText("off");
	part.off:SetPoint("RIGHT", preview, "TOPRIGHT", -6, def.key == "counter" and (def.y - 30) or def.y);
	return part;
end

local function FillPart(part, packId)
	local def = part.def;
	if def.key == "counter" then
		local style = ns.GetStyle(packId, "crit");
		local pack = ns.GetPack(packId);
		local accent = (pack and pack.accentColor) or style.color or { 1.0, 0.78, 0.25 };
		local session, total, _, best = ns.CritCounts();
		local inner = WIDTH - 20;

		local mainText = ns.FormatCount(session) .. (session == 1 and " crit" or " crits");
		FitText(part.main, mainText, style.fontPath, 14, "OUTLINE", inner);
		part.main:SetTextColor(accent[1], accent[2], accent[3]);

		local subText = ns.FormatCount(total) .. " total" .. (best and (", best " .. ns.FormatCount(best)) or "");
		local sf, ss, sflags = unpack(part.subFont);
		FitText(part.sub, subText, sf or "Fonts\\FRIZQT__.TTF", ss or 10, sflags or "", inner);

		local w = math.max(part.main:GetStringWidth(), part.sub:GetStringWidth()) + 16;
		part:SetSize(math.max(96, w), part.main:GetStringHeight() + part.sub:GetStringHeight() + 12);
		part.styleAlpha = 1.0;
		return;
	end

	local style = ns.GetStyle(packId, def.action);
	local color = style.color or { 1, 1, 1 };
	local text;
	if def.key == "bubbleCount" then
		text = "#" .. ns.FormatCount(128);
	elseif def.key == "milestones" then
		local mAct = ns.GetAction(packId, "milestone");
		local tpl = (mAct and mAct.textTemplate) or "{count} CRITS!";
		text = tpl:gsub("{count}", ns.FormatCount(1000));
	else
		text = (style.texts and style.texts[1]) or "CRIT!";
	end

	local showIcon = part.icon ~= nil and style.icon ~= nil;
	part.text:SetShown(not showIcon);
	if part.icon then
		part.icon:SetShown(showIcon);
		if showIcon then
			part.icon:SetTexture(style.icon);
			part.icon:SetVertexColor(color[1], color[2], color[3]);
			if style.flipbook and ns.SetFlipFrame then
				ns.SetFlipFrame(part.icon, style.flipbook, 0);
			else
				part.icon:SetTexCoord(0, 1, 0, 1);
			end
		end
	end

	local fontScale = (ns.db and ns.db.fontScale) or 1.0;
	local targetSize = math.max(10, math.floor(def.size * fontScale + 0.5));
	local maxW = (part.accent and style.accentIcon) and (MAX_TEXT_W - 20) or MAX_TEXT_W;
	FitText(part.text, text, style.fontPath, targetSize, style.outline, maxW);
	part.text:SetTextColor(color[1], color[2], color[3]);
	part.text:SetShadowColor(style.shadowColor[1], style.shadowColor[2], style.shadowColor[3], style.shadowColor[4] or 1);
	part.text:SetShadowOffset(style.shadowOffset[1] or 0, style.shadowOffset[2] or -2);

	if part.accent then
		local hasAcc = (not showIcon) and style.accentIcon ~= nil;
		part.accent:SetShown(hasAcc);
		if hasAcc then
			part.accent:SetTexture(style.accentIcon);
			part.accent:SetVertexColor(color[1], color[2], color[3]);
		end
	end

	part.styleAlpha = style.alpha or 1.0;
end

local function IsEnabledInGame(def)
	if not ns.db or not ns.db[def.key] then
		return false;
	end
	for _, need in ipairs(def.needs) do
		if not ns.db[need] then
			return false;
		end
	end
	return true;
end

local function ApplyAlphas(preview)
	for key, part in pairs(preview.parts) do
		local a = part.baseAlpha or 1.0;
		if preview.highlight then
			a = (key == preview.highlight) and part.styleAlpha or (a * DIM_ALPHA);
		end
		part:SetAlpha(a);
	end
end

local function OnPopUpdate(preview, elapsed)
	local part = preview.parts[preview.highlight];
	if not part then
		preview:SetScript("OnUpdate", nil);
		return;
	end
	preview.popAge = preview.popAge + elapsed;
	local s = ns.PopScale(preview.popAge);
	part:SetScale(s);
	SetPartPoint(preview, part, s);
	if preview.popAge >= POP_DURATION then
		preview:SetScript("OnUpdate", nil);
	end
end

function ns.CreatePreview(parent)
	local preview = CreateFrame("Frame", nil, parent);
	preview:SetSize(WIDTH, HEIGHT);

	local bg = preview:CreateTexture(nil, "BACKGROUND");
	bg:SetAllPoints();
	bg:SetColorTexture(0.04, 0.04, 0.06, 0.65);

	local title = preview:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall");
	title:SetPoint("TOP", 0, -10);
	title:SetText("Live Preview");

	preview.parts = {};
	for _, def in ipairs(PARTS) do
		preview.parts[def.key] = CreatePart(preview, def);
	end

	function preview:Refresh()
		local packId = ActivePackId();
		for _, def in ipairs(PARTS) do
			local part = self.parts[def.key];
			FillPart(part, packId);
			local on = IsEnabledInGame(def);
			part.baseAlpha = on and part.styleAlpha or OFF_ALPHA;
			part.off:SetShown(not on);
		end
		ApplyAlphas(self);
	end

	function preview:Highlight(key)
		local target = key and self.parts[key] and key or nil;
		if self.highlight and self.parts[self.highlight] then
			local prev = self.parts[self.highlight];
			prev:SetScale(1.0);
			SetPartPoint(self, prev, 1.0);
		end
		self.highlight = target;
		if target then
			self.popAge = 0;
			self:SetScript("OnUpdate", OnPopUpdate);
		else
			self:SetScript("OnUpdate", nil);
		end
		ApplyAlphas(self);
	end

	return preview;
end
