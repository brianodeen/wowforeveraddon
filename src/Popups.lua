-- ForeverFX Popups: pooled animated floating text, custom fonts, accent icons,
-- and flipbook sprite popups driven by Manifest styles + Appearance overrides.

local _, ns = ...;

local DEFAULT_LIFETIME = 1.6;
local DEFAULT_FADE = 0.45;
local DEFAULT_RISE = 40;
local POP_DURATION = 0.22;
local MAX_POPUPS = 8;
local COUNT_SIZE = 15;

local popups = {};

function ns.SetFlipFrame(texture, flipbook, frameIndex)
	local frames = flipbook.frames or 1;
	local cols = flipbook.cols or 1;
	local rows = flipbook.rows or 1;
	local i = frameIndex % frames;
	local col = i % cols;
	local row = math.floor(i / cols);
	texture:SetTexCoord(col / cols, (col + 1) / cols, row / rows, (row + 1) / rows);
end

function ns.PopScale(age)
	if age >= POP_DURATION then
		return 1.0;
	end
	local t = age / POP_DURATION;
	if t < 0.5 then
		return 0.5 + 0.75 * (t / 0.5);
	end
	return 1.25 - 0.25 * ((t - 0.5) / 0.5);
end

function ns.GetStyle(packId, actionId)
	local act = ns.GetAction(packId, actionId);
	if not act and actionId == "parry" then
		act = ns.GetAction(packId, "dodge");
	end
	if not act then
		act = ns.GetAction(packId, "crit");
	end
	local raw = (act and act.style) or {};
	local db = ns.db;

	local fontId = (db and db.fontOverride and db.fontOverride ~= "pack") and db.fontOverride or raw.font;
	local outline = (db and db.outlineOverride and db.outlineOverride ~= "pack") and db.outlineOverride or (raw.outline or "THICKOUTLINE");
	local fontScale = (db and db.fontScale) or 1.0;

	return {
		fontPath = ns.ResolveFont(fontId),
		fontSize = math.max(10, math.floor(((raw.fontSize or 30) * fontScale) + 0.5)),
		outline = outline == "NONE" and "" or outline,
		color = raw.color or { 1.0, 0.82, 0.25 },
		shadowColor = raw.shadowColor or { 0, 0, 0, 0.9 },
		shadowOffset = raw.shadowOffset or { 0, -2 },
		scale = raw.scale or 1.0,
		alpha = raw.alpha or 1.0,
		lifetime = raw.lifetime or DEFAULT_LIFETIME,
		rise = raw.rise ~= nil and raw.rise or DEFAULT_RISE,
		fadeTime = raw.fadeTime or DEFAULT_FADE,
		scatter = raw.scatter,
		icon = raw.icon,
		iconSize = raw.iconSize or 64,
		flipbook = raw.flipbook,
		accentIcon = raw.accentIcon,
		maxTilt = raw.maxTilt,
		texts = (act and act.texts) or { "CRIT!" },
	};
end

local function OnUpdate(self, elapsed)
	self.age = self.age + elapsed;
	local style = self.style;
	local lifetime = self.lifetime;
	if self.age >= lifetime then
		if self.pivot and self.pivot.rotGroup then
			self.pivot.rotGroup:Stop();
		end
		self:Hide();
		return;
	end
	local fadeTime = self.fadeTime;
	local fade = self.age > (lifetime - fadeTime) and math.max(0, (lifetime - self.age) / fadeTime) or 1.0;
	local scale = math.max(0.05, style.scale * self.boost * ns.PopScale(self.age));

	if self.showsIcon and style.flipbook then
		ns.SetFlipFrame(self.icon, style.flipbook, math.floor(self.age * (style.flipbook.fps or 24)));
	end

	self:SetScale(scale);
	self:SetAlpha(style.alpha * math.min(1.0, self.age / 0.08) * fade);
	self:ClearAllPoints();
	local dy = self.rise * (self.age / lifetime);
	self:SetPoint("CENTER", UIParent, "CENTER", self.x / scale, (self.y + dy) / scale);
end

local function CreatePopup()
	local f = CreateFrame("Frame", nil, UIParent);
	f:SetFrameStrata("FULLSCREEN_DIALOG");
	f:SetSize(360, 100);
	f:Hide();

	f.pivot = CreateFrame("Frame", nil, f);
	f.pivot:SetAllPoints();

	f.text = f.pivot:CreateFontString(nil, "OVERLAY");
	f.text:SetPoint("CENTER");

	f.accent = f.pivot:CreateTexture(nil, "OVERLAY");
	f.accent:SetSize(22, 22);
	f.accent:SetPoint("LEFT", f.text, "RIGHT", 6, 8);

	f.icon = f.pivot:CreateTexture(nil, "OVERLAY");
	f.icon:SetSize(64, 64);
	f.icon:SetPoint("CENTER");

	f.count = f.pivot:CreateFontString(nil, "OVERLAY");

	f:SetScript("OnUpdate", OnUpdate);
	return f;
end

local function AcquirePopup()
	local oldest;
	for _, f in ipairs(popups) do
		if not f:IsShown() then
			return f;
		end
		if not oldest or f.age > oldest.age then
			oldest = f;
		end
	end
	if #popups < MAX_POPUPS then
		local f = CreatePopup();
		popups[#popups + 1] = f;
		return f;
	end
	return oldest;
end

local function PickCaption(style, clip)
	if clip and clip.caption and clip.caption ~= "" then
		return clip.caption;
	end
	local texts = style.texts;
	if texts and #texts > 0 then
		return texts[math.random(#texts)];
	end
	return "CRIT!";
end

function ns.ShowPopup(opts)
	local style = ns.GetStyle(opts.packId, opts.actionId);
	local clip = opts.clip;
	local color = (clip and clip.color) or style.color;

	local f = AcquirePopup();
	f.style = style;
	f.boost = opts.scaleBoost or 1.0;
	f.age = 0;

	local sx = style.scatter and style.scatter.x or 0;
	local sy = style.scatter and style.scatter.y or 0;
	f.x = (opts.x or 0) + (sx > 0 and math.random(-sx, sx) or 0);
	f.y = (opts.y or 0) + (sy > 0 and math.random(-sy, sy) or 0);

	f.lifetime = (opts.scaleBoost and opts.scaleBoost > 1.0) and (style.lifetime * 1.35) or style.lifetime;
	f.rise = (opts.scaleBoost and opts.scaleBoost > 1.0) and math.max(style.rise, DEFAULT_RISE) or style.rise;
	f.fadeTime = style.fadeTime;

	local useIcon = (not opts.text) and style.icon ~= nil;
	f.showsIcon = useIcon;
	f.text:SetShown(not useIcon);
	f.icon:SetShown(useIcon);

	if useIcon then
		f.icon:SetTexture(style.icon);
		f.icon:SetSize(style.iconSize, style.iconSize);
		f.icon:SetVertexColor(color[1], color[2], color[3]);
		if style.flipbook then
			ns.SetFlipFrame(f.icon, style.flipbook, 0);
		else
			f.icon:SetTexCoord(0, 1, 0, 1);
		end
	else
		ns.SafeSetFont(f.text, style.fontPath, style.fontSize, style.outline);
		f.text:SetShadowColor(style.shadowColor[1], style.shadowColor[2], style.shadowColor[3], style.shadowColor[4] or 1);
		f.text:SetShadowOffset(style.shadowOffset[1] or 0, style.shadowOffset[2] or -2);
		f.text:SetText(opts.text or PickCaption(style, clip));
		f.text:SetTextColor(color[1], color[2], color[3]);
	end

	local showAccent = (not useIcon) and style.accentIcon ~= nil;
	f.accent:SetShown(showAccent);
	if showAccent then
		f.accent:SetTexture(style.accentIcon);
		f.accent:SetVertexColor(color[1], color[2], color[3]);
	end

	f.count:SetShown(opts.count ~= nil);
	if opts.count then
		ns.SafeSetFont(f.count, style.fontPath, COUNT_SIZE, "OUTLINE");
		f.count:SetShadowColor(0, 0, 0, 1);
		f.count:SetShadowOffset(0, -1);
		f.count:ClearAllPoints();
		f.count:SetPoint("TOP", useIcon and f.icon or f.text, "BOTTOM", 0, -3);
		f.count:SetText("#" .. ns.FormatCount(opts.count));
		f.count:SetTextColor(color[1], color[2], color[3]);
	end

	local angle = (style.maxTilt == 0) and 0 or (ns.RandomTiltAngle and ns.RandomTiltAngle(1.0) or 0);
	OnUpdate(f, 0);
	f:Show();
	if ns.SetFrameAngle then
		ns.SetFrameAngle(f.pivot, angle, (f.lifetime or 3) + 5);
	end
end
