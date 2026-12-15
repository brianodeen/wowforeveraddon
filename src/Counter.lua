-- ForeverFX Counter: draggable on-screen crit counter styled with the active
-- pack's font and accent color.

local _, ns = ...;

local PAD = 10;
local counterFrame = nil;

local function PlaceCounter(f)
	f:ClearAllPoints();
	f:SetPoint("CENTER", UIParent, "CENTER", ns.db.counterX or 300, ns.db.counterY or -120);
end

local function ActivePackId()
	local p = ns.db and ns.db.pack;
	if p == ns.MIX or not p then
		return ns.MANIFEST.packs and ns.MANIFEST.packs[1] and ns.MANIFEST.packs[1].id or "default";
	end
	return p;
end

local function CreateCounter()
	local f = CreateFrame("Frame", nil, UIParent);
	f:SetFrameStrata("MEDIUM");
	f:SetClampedToScreen(true);
	f:SetMovable(true);
	f:EnableMouse(true);
	f:RegisterForDrag("LeftButton");

	local bg = f:CreateTexture(nil, "BACKGROUND");
	bg:SetAllPoints();
	bg:SetColorTexture(0, 0, 0, 0.5);

	f.main = f:CreateFontString(nil, "OVERLAY");
	f.main:SetPoint("TOP", 0, -6);

	f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall");
	f.sub:SetPoint("TOP", f.main, "BOTTOM", 0, -2);

	f:SetScript("OnDragStart", f.StartMoving);
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing();
		local x, y = self:GetCenter();
		local cx, cy = UIParent:GetCenter();
		ns.db.counterX = math.floor(x - cx + 0.5);
		ns.db.counterY = math.floor(y - cy + 0.5);
		PlaceCounter(self);
	end);
	f:SetScript("OnEnter", function(self)
		local cmd = (ns.MANIFEST.meta and ns.MANIFEST.meta.slashCommand) or "/ffx";
		GameTooltip:SetOwner(self, "ANCHOR_TOP");
		GameTooltip:SetText("Crit Counter", 1, 1, 1);
		GameTooltip:AddLine("Drag to move. Configure or reset under " .. cmd .. ".", nil, nil, nil, true);
		GameTooltip:Show();
	end);
	f:SetScript("OnLeave", GameTooltip_Hide);
	return f;
end

function ns.UpdateCounter()
	if not ns.db or not ns.db.counter then
		if counterFrame then
			counterFrame:Hide();
		end
		return;
	end
	if not counterFrame then
		counterFrame = CreateCounter();
		PlaceCounter(counterFrame);
	end

	local packId = ActivePackId();
	local style = ns.GetStyle(packId, "crit");
	local pack = ns.GetPack(packId);
	local accent = (pack and pack.accentColor) or style.color or { 1.0, 0.78, 0.25 };

	ns.SafeSetFont(counterFrame.main, style.fontPath, 18, "OUTLINE");
	counterFrame.main:SetTextColor(accent[1], accent[2], accent[3]);

	local session, total, _, best = ns.CritCounts();
	counterFrame.main:SetText(ns.FormatCount(session) .. (session == 1 and " crit" or " crits"));
	counterFrame.sub:SetText(ns.FormatCount(total) .. " total" .. (best and (", best " .. ns.FormatCount(best)) or ""));

	local w = math.max(counterFrame.main:GetStringWidth(), counterFrame.sub:GetStringWidth()) + 2 * PAD;
	local h = counterFrame.main:GetStringHeight() + counterFrame.sub:GetStringHeight() + 14;
	counterFrame:SetSize(math.max(90, w), math.max(36, h));
	counterFrame:Show();
end
