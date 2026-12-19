# Console Unlocker

A mod that unlocks the in-game dev-console.

## Usage

Press the **F1** key to open the console.

### Commands

The complete list of console commands is available in `Wandering_Sword/Content/JH/JHNeoUI_Common/Modules/GMCommand/BPMV_GMCommand.uasset` of `Wandering_Sword-WindowsNoEditor.pak`.

#### Items, Currency, Stats & Skills

```text
additem       <ItemId> [Quantity]              Calls ItemManager::AddItem(id, 1, None, false) in a loop (default 1)
addranditem   <ItemId> [Quantity]              Same loop, using EItemRandPoolType::Fusion (2)
addmoney      <Money>                          Calls ItemFuncLib::AddMoney(Money)
addsexp       <MartialPoints>                  Calls SkillFuncLib::AddSkillExp for team indices 0..20 (not just player)
addjm         <MeridianPoints>                 Calls NPCManager::SetJingMaiPoint for team indices 0..30 (sets, does not add)
addskill      <SkillId> [SkillLevel]           Calls SkillFuncLib::AddSkillToTeam(0, SkillId, Level, false) (default level 1)
anpcskill     <NPCId> <SkillId> [SkillLevel]   Calls SkillFuncLib::AddSkillToTeam(NPCId, SkillId, Level, false) (default level 1 if omitted or <= 0)
sleep                                          Heals party via EActionType::HealthTeam (21) with Num = 999999
```

#### Party, NPCs & Affinity

```text
addnpc        <NPCId>                          Calls FL_JieKou::AddNpc_Team(NPCId) and adds +20 affinity (EActionType::CYHD = 13)
removenpc     <NPCId>                          Calls FL_JieKou::RemoveNpc_Team(NPCId)
addfriendship <NPCId> <Amount>                 Applies EActionType::CYHD (13) with float Amount (ObjectState = null)
addaffinity   <NPCId> <Amount>                 Applies EActionType::CYHD (13) with float(int(Amount)) (ObjectState = SceneHero); requires 2nd space
npctalk       <Key>                            Opens dialog from NPCResManager::BP_GetNPCTalkDlgContents(FName(Key))
trigger       <Key>                            Opens dialog from TextResManager::BP_GetTriggerDlgContents(FName(Key))
```

#### Quests

```text
addtask       <QuestId> [State]                Calls QuestFuncLib::JumpStep(QuestId, 0, step); omitted -> Accept (1)
                                                 State: 0 = Request (0), 1 = Accept (1), 2 = Failing (9), 4 = Finish (4); others (incl. 3) no-op
CTask         <QuestId> [State]                If no State -> JumpStep(Accept). If State == 4 -> QuestManager::FinishQuest(QuestId); others no-op
gettask       <QuestId>                        Prints EQuestStep name (None, Requested, Faild, UnRequest, Finished)
deltask       <QuestId>                        Calls QuestManager::DelQuest(QuestId)
```

#### Movement, Maps & World

```text
openlevel     <LevelSuffix>                    Loads LV_<LevelSuffix>_P via ChangeSceneMap (e.g., 03 -> LV_03_P)
tomap         <MapId>                          Teleports to map table ID via ChangeSceneMapWithId
tomapbox      <MapId>                          Teleports to MapId, waits 0.2s, prints total count of 17 chest BP classes, and calls Gather() on all of them
boxnum                                         Calls NPCFuncLib::ObserveTreasuresNum()
moveto        <X> <Y> <Z>                      Calls SceneHero::K2_SetActorLocation((X, Y, Z))
movetonpc     <NPCId>                          Teleports SceneHero near BP_SceneNPC_C (Y - 100 if facing Left/Up, Y + 100 if Right/Down)
setspeed      <Speed>                          Sets BP_SceneHero_C.CharacterMovement.MaxWalkSpeed = float(int(Speed))
```

#### Visibility & UI

```text
sethide                                        Sets SceneHero::bVisible = false (prints "隐身")
setshow                                        Sets SceneHero::bVisible = true (prints "取消隐身")
hidehero                                       Calls SceneHero::SetActorHiddenInGame(true)
showhero                                       Calls SceneHero::SetActorHiddenInGame(false)
hidenpc                                        SetActorHiddenInGame(true) on SceneHero and all BP_SceneNPC_C actors
shownpc                                        SetActorHiddenInGame(false) on SceneHero and all BP_SceneNPC_C actors
hideui                                         Calls JHNeoUISubsystem::GM_HideUI(0)
showui                                         Calls JHNeoUISubsystem::GM_ShowUI()
hidep                                          Calls JHNeoUISubsystem::GM_HidePortrait()
showp                                          Calls JHNeoUISubsystem::GM_ShowPortrait()
hide2ui                                        Calls JHNeoUISubsystem::GM_HidePortraitAndMainButtons()
show2ui                                        Calls JHNeoUISubsystem::GM_ShowPortraitAndMainButtons()
```

#### Mode, Cutscenes, Meta & Misc

```text
setmode        <0|1>                           Sets JHGameInstance::TurnMode (0 = TurnBase, 1 = RealTime; reads 1 char after space)
cgrate                                         Sets PlayRate = 10 on every LevelSequenceActor's sequence player in the scene
startscore                                     Calls SaveManager::SetScore(100, true) (overrides NG+ score to 100) and prints "重置成功"
unlocktoken                                    Calls NPCFuncLib::UnlockAllTokens()
reseta                                         Executes console command "ResetAllAchievements"
towerextrabuff <HiddenIndex>                   Calls NPCFuncLib::SetTowerClimbingApplyExtraBuff(HiddenIndex)
```

### Id List

- [Wandering Sword Item Ids v1.23.26](https://pastebin.com/9GmwrMbh)
- [Wandering Sword Skill Ids v1.23.26](https://pastebin.com/qYWMcHdc)

#### Extracting Id List

- Unpack the relevant `.locres` localization files from the Game's `.pak` file (`Wandering_Sword-WindowsNoEditor.pak`), using tools like [FModel](https://github.com/4sval/FModel), [repak](https://github.com/trumank/repak), or UnrealPak, etc.
- Which can then be exported to .csv using tools like [UnrealLocres](https://github.com/akintos/UnrealLocres).

- For example, here's the path to the Items and Skills localization files in the game's pak:

    ```
    Wandering_Sword/Content/Localization/Items道具表/en/Items道具表.locres
    Wandering_Sword/Content/Localization/Skills技能表/en/Skills技能表.locres
    ```

    With v1.24.28, it's Buff与道具 instead of Items道具表.
