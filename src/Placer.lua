-- ForeverFX Placer: interactive anchor editor (/ffx move) for floating text spots.

local _, ns = ...;

local SPOT_ACTION = { crit = "crit", hurt = "hurt", tank = "dodge", kill = "kill" };
local PAD = 10;

local bar = nil;
local holders = {};
local reopenOptions = false;

local function ActivePackId()
	local p = ns.db and ns.db.pack;
	if p == ns.MIX or not p then
		return ns.MANIFEST.packs and ns.MANIFEST.packs[1] and ns.MANIFEST.packs[1].id or "default";
	end
	return p;
end

local function PlaceHolder(f)
	local pos = (ns.db and ns.db.bubblePos and ns.db.bubblePos[f.spot]) or { x = 40, y = 140 };
	f:ClearAllPoints();
	f:SetPoint("CENTER", UIParent, "CENTER", pos.x, pos.y);
end

local function DressHolder(f)
	local actionId = SPOT_ACTION[f.spot] or "crit";
	local style = ns.GetStyle(ActivePackId(), actionId);
	local color = style.color or { 1, 1, 1 };
	local icon = style.icon;

	f.text:SetShown(not icon);
	f.icon:SetShown(icon ~= nil);

	local w, h;
	if icon then
		local sz = (style.iconSize or 64) * (style.scale or 1);
		f.icon:SetTexture(icon);
		f.icon:SetVertexColor(color[1], color[2], color[3]);
		f.icon:SetSize(sz, sz);
		if style.flipbook and ns.SetFlipFrame then
			ns.SetFlipFrame(f.icon, style.flipbook, 0);
		else
			f.icon:SetTexCoord(0, 1, 0, 1);
		end
		w, h = sz, sz;
	else
		local sample = (style.texts and style.texts[1]) or ns.SPOT_LABELS[f.spot] or "TEXT";
		ns.SafeSetFont(f.text, style.fontPath, math.max(12, math.floor(style.fontSize * (style.scale or 1) + 0.5)), style.outline);
		f.text:SetShadowColor(style.shadowColor[1], style.shadowColor[2], style.shadowColor[3], style.shadowColor[4] or 1);
		f.text:SetShadowOffset(style.shadowOffset[1] or 0, style.shadowOffset[2] or -2);
		f.text:SetText(sample);
		f.text:SetTextColor(color[1], color[2], color[3]);
		w, h = f.text:GetStringWidth(), f.text:GetStringHeight();
	end
	f:SetSize(math.max(60, w + 2 * PAD), math.max(30, h + 2 * PAD));
end

local function CreateHolder(spot)
	local f = CreateFrame("Frame", nil, UIParent);
	f.spot = spot;
	f:SetFrameStrata("FULLSCREEN_DIALOG");
	f:SetClampedToScreen(true);
	f:SetMovable(true);
	f:EnableMouse(true);
	f:RegisterForDrag("LeftButton");

	local bg = f:CreateTexture(nil, "BACKGROUND");
	bg:SetAllPoints();
	bg:SetColorTexture(0, 0, 0, 0.45);

	f.text = f:CreateFontString(nil, "OVERLAY");
	f.text:SetPoint("CENTER");

	f.icon = f:CreateTexture(nil, "OVERLAY");
	f.icon:SetPoint("CENTER");

	f.label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall");
	f.label:SetPoint("TOP", f, "BOTTOM", 0, -4);
	f.label:SetText((ns.SPOT_LABELS and ns.SPOT_LABELS[spot]) or spot);

	f:SetScript("OnDragStart", f.StartMoving);
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing();
		local x, y = self:GetCenter();
		local cx, cy = UIParent:GetCenter();
		ns.db.bubblePos[self.spot] = { x = math.floor(x - cx + 0.5), y = math.floor(y - cy + 0.5) };
		PlaceHolder(self);
	end);
	return f;
end

local function CreateBar()
	local frameName = (ns.MANIFEST.meta and ns.MANIFEST.meta.name or "ForeverFX") .. "PlacerBar";
	local f = CreateFrame("Frame", frameName, UIParent);
	f:SetFrameStrata("FULLSCREEN_DIALOG");
	f:SetSize(480, 44);
	f:SetPoint("TOP", 0, -80);
	f:EnableMouse(true);
	f:Hide();

	local bg = f:CreateTexture(nil, "BACKGROUND");
	bg:SetAllPoints();
	bg:SetColorTexture(0.05, 0.05, 0.08, 0.85);

	local hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
	hint:SetPoint("LEFT", 14, 0);
	hint:SetText("Drag each text box to where you want it.");

	local done = CreateFrame("Button", nil, f, "UIPanelButtonTemplate");
	done:SetSize(72, 22);
	done:SetPoint("RIGHT", -10, 0);
	done:SetText(DONE or "Done");
	done:SetScript("OnClick", function()
		f:Hide();
	end);

	local reset = CreateFrame("Button", nil, f, "UIPanelButtonTemplate");
	reset:SetSize(64, 22);
	reset:SetPoint("RIGHT", done, "LEFT", -6, 0);
	reset:SetText("Reset");
	reset:SetScript("OnClick", function()
		if ns.ResetPositions then
			ns.ResetPositions();
		end
	end);

	tinsert(UISpecialFrames, frameName);
	f:SetScript("OnHide", function()
		for _, holder in pairs(holders) do
			holder:Hide();
		end
		if reopenOptions then
			reopenOptions = false;
			C_Timer.After(0, function()
				if ns.ShowOptions then
					ns.ShowOptions("general");
				end
			end);
		end
	end);
	return f;
end

function ns.IsPlacing()
	return bar ~= nil and bar:IsShown();
end

function ns.StartPlacing()
	if ns.IsPlacing() then
		return;
	end
	bar = bar or CreateBar();
	reopenOptions = ns.HideOptions and ns.HideOptions() or false;
	for _, spot in ipairs(ns.SPOTS or { "crit", "hurt", "tank", "kill" }) do
		holders[spot] = holders[spot] or CreateHolder(spot);
		DressHolder(holders[spot]);
		PlaceHolder(holders[spot]);
		holders[spot]:Show();
	end
	bar:Show();
end

function ns.RefreshPlacing()
	if ns.IsPlacing() then
		for _, holder in pairs(holders) do
			DressHolder(holder);
			PlaceHolder(holder);
		end
	end
end

function ns.StopPlacing()
	if bar then
		bar:Hide();
	end
end
