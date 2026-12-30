local safeRegisterHook = require("utils").safeRegisterHook

local M = {}

local DIALOG_MAIN_CLASS_PATH = "/Game/JH/JHNeoUI/Modules/Dialog/BPVE_DialogModuleMain.BPVE_DialogModuleMain_C"
local DIALOG_MAIN_RENDER_VIEW_FN = DIALOG_MAIN_CLASS_PATH .. ":EVT_RenderView"
local BUTTON_GAP_Y = 8.0

---@param view UBPVE_DialogModuleMain_C
---@param container UNeoUICanvasPanelBase
local function ensureOnScreenPosition(view, container)
	local slot = container.Slot
	if not slot or not slot:IsValid() or not slot:IsA("/Script/UMG.CanvasPanelSlot") then
		return
	end
	---@cast slot UCanvasPanelSlot
	local pos = slot:GetPosition() --[[@as FVector2D]]
	-- In BPVE_DialogModuleMain.uasset, CT_GotoDH is anchored at bottom-left (0, 1)
	-- with Top = +1000.0 (parked off the bottom of the screen).
	if pos.Y <= 0 then
		return
	end
	local autoPlay = view.CT_AutoPlay
	if not autoPlay or not autoPlay:IsValid() then
		return
	end
	local autoSlot = autoPlay.Slot
	if not autoSlot or not autoSlot:IsValid() or not autoSlot:IsA("/Script/UMG.CanvasPanelSlot") then
		return
	end
	---@cast autoSlot UCanvasPanelSlot
	local autoPos = autoSlot:GetPosition() --[[@as FVector2D]]
	local size = slot:GetSize() --[[@as FVector2D]]
	slot:SetPosition({ X = autoPos.X, Y = autoPos.Y - size.Y - BUTTON_GAP_Y })
end

---@param log ToyBoxLog
function M.enable(log)
	local hooked = false

	---@param Context RemoteUnrealParam<UBPVE_DialogModuleMain_C>
	local function onRenderViewPost(Context)
		local view = Context:get()
		if not view or not view:IsValid() then
			return
		end
		local container = view.CT_GotoDH
		if not container or not container:IsValid() then
			return
		end
		local ok, err = pcall(function()
			container:SetVisual_AsContainer(true)
			ensureOnScreenPosition(view, container)
		end)
		if not ok then
			log("Warning: failed to show dialog Memories button:", err)
		end
	end

	---@return boolean
	local function tryHook()
		if hooked then
			return true
		end
		local fn = StaticFindObject(DIALOG_MAIN_RENDER_VIEW_FN)
		if not fn or not fn:IsValid() then
			return false
		end
		-- For non-/Script/ Blueprint functions, RegisterHook runs arg 2 as post-hook and ignores arg 3.
		if safeRegisterHook(DIALOG_MAIN_RENDER_VIEW_FN, onRenderViewPost, nil, log) then
			hooked = true
			return true
		end
		return false
	end

	if not tryHook() then
		-- UE4SS passes the constructed object to NotifyOnNewObject; Types.lua types Callback as fun().
		---@param _ UDialogModuleMainVE
		---@diagnostic disable-next-line: redundant-parameter
		NotifyOnNewObject("/Script/JH.DialogModuleMainVE", function(_)
			---@diagnostic disable-next-line: redundant-return-value
			return tryHook()
		end)
	end

	log("Initialized always show dialog history tweak.")
end

return M
