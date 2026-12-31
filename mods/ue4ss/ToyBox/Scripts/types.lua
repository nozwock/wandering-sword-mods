---@meta

---@alias ToyBoxBattleAutoMode "none"|"manualOnStory"|"manualOnAll"

---@class ToyBoxConfig
---@field zeroInheritanceCosts boolean
---@field multiLegacy boolean
---@field selectAllInherit boolean
---@field noStaminaCost boolean
---@field sparLootAll boolean
---@field maxCraftRolls boolean
---@field guaranteedDrops boolean
---@field noLifeSkillCosts boolean
---@field noCraftMaterials boolean
---@field noConsultCost boolean
---@field battleAutoMode ToyBoxBattleAutoMode
---@field noSaveNameLimit boolean
---@field difficultySwitcher boolean
---@field skipPillWarning boolean
---@field skipPillWarningExcludeIds integer[]?
---@field alwaysShowDialogHistory boolean
---@field upgradeAllSkills boolean
---@field sparShareMP number

---@alias ToyBoxLog fun(...: any)

---UDomainUtil_NGP with ToyBox custom properties exposing unreflected IData fields.
---@class ToyBox_DomainUtil_NGP : UDomainUtil_NGP
---@field ToyBox_SelectedInheritId int32 IData.SelectedInheritId (0x68)
---@field ToyBox_RemainingPoints int32 IData.RemainingPoints (0x88)

---UBPMV_NGP_Departure_C with ToyBox custom property for active group.
---@class ToyBox_DepartureView : UBPMV_NGP_Departure_C
---@field ToyBox_CurrentGroup int32 Active group index (0x3b0)

---UJHNeoUINGP_DepartureVM with ToyBox custom properties exposing active skill filters.
---@class ToyBox_DepartureVM : UJHNeoUINGP_DepartureVM
---@field ToyBox_SkillFilter int32 Skill subcategory filter index (0x180)
---@field ToyBox_SkillBookFilter int32 SkillBook subcategory filter index (0x184)

---UJHNeoUISaveFilesCell Blueprint subclass fields from BPVE_SaveFilesCell_*.
---@class ToyBox_SaveFilesCell : UJHNeoUISaveFilesCell
---@field BtnMain UNeoUIButtonBase?
---@field BTN_ModifyName UNeoUIButtonBase?
---@field IMG_Screenshot UNeoUIImageBase?
---@field TXT_Scene UNeoUITextBlockBase?

---BPVE_SimpleTip_C Blueprint subclass fields.
---@class ToyBox_SimpleTip : UUserWidget
---@field TXT_MAIN UNeoUITextBlockBase?

---UJHNeoUISkillCoreView Blueprint subclass fields from BPMV_SkillCore.
---@class ToyBox_SkillCoreView : UJHNeoUISkillCoreView
---@field BTN_MaxUpgrading UJHCommon_Btn_Free_C?
---@field IMG_GamepadKeyTip_X UWidget?

---UJHNeoUISkillCoreVM with ToyBox custom property exposing active NPCId.
---@class ToyBox_SkillCoreVM : UJHNeoUISkillCoreVM
---@field ToyBox_SkillCoreNPCId int32 Active NPCId (0x150)
