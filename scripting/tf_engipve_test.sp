/**
 * Tests for tf_engipve. Run them with:
 *
 *     sptest test scripting/tf_engipve_test.sp
 */
#include "tf_engipve.sp"
#include <sptest>
#include <sptest/tf2attributes>
#include <sptest/tf_econ_data>
#include <sptest/tf2items>

#define WEAPON_SHOTGUN          199
#define WEAPON_WIDOWMAKER       527
#define WEAPON_FRONTIER_JUSTICE 141
#define WEAPON_POMSON           588
#define WEAPON_WRENCH           7
#define WEAPON_WRANGLER         140

public void BeforePluginStart()
{
    // Convars the game defines, which the plugin looks up with FindConVar.
    SPTest_GameConVar("tf_bot_quota", "0");
    SPTest_GameConVar("tf_gamemode_cp", "0");
    SPTest_GameConVar("tf_bot_force_class", "");
    SPTest_GameConVar("tf_bot_auto_vacate", "1");
    SPTest_GameConVar("tf_bot_difficulty", "1");
    SPTest_GameConVar("mp_disable_respawn_times", "0");
    SPTest_GameConVar("mp_teams_unbalance_limit", "1");
    SPTest_GameConVar("tf_bot_max_teleport_entrance_travel", "1500");
}

//-------------------------------------------------------//
// Helpers
//-------------------------------------------------------//

/** Defines the weapons the shipped config hands out, in the econ schema and in their weapon slots. */
void DefineConfigWeapons()
{
    TF2EconFake_DefineItem(WEAPON_SHOTGUN, "tf_weapon_shotgun");
    TF2EconFake_DefineItem(WEAPON_WIDOWMAKER, "tf_weapon_shotgun_primary");
    TF2EconFake_DefineItem(WEAPON_FRONTIER_JUSTICE, "tf_weapon_sentry_revenge");
    TF2EconFake_DefineItem(WEAPON_POMSON, "tf_weapon_drg_pomson");
    TF2EconFake_DefineItem(WEAPON_WRENCH, "tf_weapon_wrench");
    TF2EconFake_DefineItem(GOLDEN_PAN_DEFID, "saxxy");

    SPTest_DefineItem(WEAPON_SHOTGUN, TFWeaponSlot_Primary);
    SPTest_DefineItem(WEAPON_WIDOWMAKER, TFWeaponSlot_Primary);
    SPTest_DefineItem(WEAPON_FRONTIER_JUSTICE, TFWeaponSlot_Primary);
    SPTest_DefineItem(WEAPON_POMSON, TFWeaponSlot_Primary);
    SPTest_DefineItem(WEAPON_WRENCH, TFWeaponSlot_Melee);
    SPTest_DefineItem(GOLDEN_PAN_DEFID, TFWeaponSlot_Melee);
}

/** Connects a client and makes them a given class, as if they had spawned as it. */
int ConnectAs(const char[] name, TFClassType class, ClientKind kind = ClientKind_Human)
{
    int client = SPTest_ConnectClient(name, kind);
    SetEntProp(client, Prop_Send, "m_iClass", view_as<int>(class));
    return client;
}

void FireInventoryApplication(int client)
{
    Event event = CreateEvent("post_inventory_application");
    event.SetInt("userid", GetClientUserId(client));
    event.Fire();
}

void FirePlayerDeath(int client)
{
    Event event = CreateEvent("player_death");
    event.SetInt("userid", GetClientUserId(client));
    event.Fire();
}

void FireRoundStart(bool fullReset)
{
    Event event = CreateEvent("teamplay_round_start");
    event.SetInt("full_reset", fullReset ? 1 : 0);
    event.Fire();
}

void FireRoundWin(bool fullRound)
{
    Event event = CreateEvent("teamplay_round_win");
    event.SetInt("full_round", fullRound ? 1 : 0);
    event.Fire();
}

void FireSetupFinished()
{
    CreateEvent("teamplay_setup_finished").Fire();
}

void FirePointCaptured()
{
    CreateEvent("teamplay_point_captured").Fire();
}

/** Creates a trigger whose m_iTeamNum, as the PointIsWithin detour reads it from memory, is the given team. */
int CreateTriggerOfTeam(TFTeam team)
{
    int trigger = SPTest_CreateEntity("func_respawnroom");
    StoreToAddress(GetEntityAddress(trigger) + view_as<Address>(g_nOffset_CBaseEntity_m_iTeamNum), view_as<int>(team), NumberType_Int8);
    return trigger;
}

MRESReturn CallPointIsWithin(int trigger, any& within)
{
    float point[3] = { 0.0, 0.0, 0.0 };
    return view_as<MRESReturn>(SPTest_CallDetour("PointIsWithin", within, GetEntityAddress(trigger), point));
}

MRESReturn CallCreateRagdollEntity(int client)
{
    any unused;
    return view_as<MRESReturn>(SPTest_CallDetour("CTFPlayer::CreateRagdollEntity", unused, client,
                                                 false, false, false, false, false, false, false, false, 0, false));
}

/** Loads a Weapons section the way Config_Load does, replacing the shipped config's weapons. */
void LoadWeaponsFromString(const char[] config)
{
    KeyValues kv = new KeyValues("Weapons");
    kv.ImportFromString(config);
    Config_LoadWeaponsFromKV(kv);
    delete kv;
}

//-------------------------------------------------------//
// Config
//-------------------------------------------------------//

public void Test_AppliesBotConVarsFromConfig()
{
    SPTest_AssertConVar("tf_bot_quota", "16");
    SPTest_AssertConVar("tf_bot_difficulty", "3");
    SPTest_AssertConVar("tf_bot_force_class", "engineer");
    SPTest_AssertConVar("tf_bot_auto_vacate", "0");
    SPTest_AssertConVar("mp_disable_respawn_times", "1");
    SPTest_AssertConVar("mp_teams_unbalance_limit", "0");
    SPTest_AssertConVar("tf_bot_max_teleport_entrance_travel", "-1");
}

public void Test_LoadsEveryBotNameInOrder()
{
    SPTest_AssertEquals(17, g_hBotNames.Length);

    char name[PLATFORM_MAX_PATH];
    g_hBotNames.GetString(0, name, sizeof(name));
    SPTest_AssertStrEquals("Uncle Brain", name);
    g_hBotNames.GetString(16, name, sizeof(name));
    SPTest_AssertStrEquals("Uncle Frames", name);
}

public void Test_LoadsPlayerAttributes()
{
    SPTest_AssertEquals(4, g_hPlayerAttributes.Length);

    TFAttribute attrib;
    g_hPlayerAttributes.GetArray(0, attrib);
    SPTest_AssertStrEquals("metal regen", attrib.m_szName);
    SPTest_AssertFloatEquals(500.0, attrib.m_flValue);

    g_hPlayerAttributes.GetArray(1, attrib);
    SPTest_AssertStrEquals("maxammo metal increased", attrib.m_szName);
    SPTest_AssertFloatEquals(2.5, attrib.m_flValue);
}

public void Test_LoadsInlinePrimaryWeapons()
{
    SPTest_AssertEquals(4, g_hPrimaryWeapons.Length);

    BotItem item;
    g_hPrimaryWeapons.GetArray(0, item);
    SPTest_AssertEquals(WEAPON_SHOTGUN, item.m_iItemDefinitionIndex);
    SPTest_AssertEquals(INVALID_HANDLE, item.m_Attributes, "an inline weapon has no attributes");

    g_hPrimaryWeapons.GetArray(3, item);
    SPTest_AssertEquals(WEAPON_POMSON, item.m_iItemDefinitionIndex);
}

public void Test_LoadsMeleeWeaponWithItsAttributes()
{
    SPTest_AssertEquals(1, g_hMeleeWeapons.Length);

    BotItem item;
    g_hMeleeWeapons.GetArray(0, item);
    SPTest_AssertEquals(WEAPON_WRENCH, item.m_iItemDefinitionIndex);
    SPTest_AssertEquals(1, item.m_Attributes.Length);

    TFAttribute attrib;
    item.m_Attributes.GetArray(0, attrib);
    SPTest_AssertStrEquals("fire rate bonus", attrib.m_szName);
    SPTest_AssertFloatEquals(0.6, attrib.m_flValue);
}

public void Test_LeavesSecondaryWeaponsUnsetWhenTheConfigHasNone()
{
    SPTest_AssertEquals(INVALID_HANDLE, g_hSecondaryWeapons);
}

public void Test_LoadsCosmeticsWithTheirAttributes()
{
    SPTest_AssertEquals(3, g_hBotCosmetics.Length);

    BotItem item;
    g_hBotCosmetics.GetArray(1, item);
    SPTest_AssertEquals(30420, item.m_iItemDefinitionIndex);
    SPTest_AssertEquals(3, item.m_Attributes.Length);

    TFAttribute attrib;
    item.m_Attributes.GetArray(2, attrib);
    SPTest_AssertStrEquals("attach particle effect", attrib.m_szName);
    SPTest_AssertFloatEquals(61.0, attrib.m_flValue);
}

public void Test_ReloadCommandReappliesTheConfig()
{
    SPTest_SetConVar("tf_bot_quota", "3");

    SPTest_RunCommand(0, "sm_engipve_reload");

    SPTest_AssertConVar("tf_bot_quota", "16");
    SPTest_AssertOutputContains("[SM] Engineer PVE config was reloaded!");
}

public void Test_ReloadCommandReplacesListsInsteadOfAppending()
{
    SPTest_RunCommand(0, "sm_engipve_reload");

    SPTest_AssertEquals(17, g_hBotNames.Length);
    SPTest_AssertEquals(3, g_hBotCosmetics.Length);
    SPTest_AssertEquals(4, g_hPrimaryWeapons.Length);
    SPTest_AssertEquals(4, g_hPlayerAttributes.Length);
}

public void Test_ReloadCommandNeedsAdminAccess()
{
    int client = SPTest_ConnectClient("Alice");
    SPTest_SetConVar("tf_bot_quota", "3");

    SPTest_RunCommand(client, "sm_engipve_reload");

    SPTest_AssertMessage(client, MessageDest_Console, "[SM] You do not have access to this command.");
    SPTest_AssertConVar("tf_bot_quota", "3");
}

public void Test_ReloadCommandRunsForAnAdminWhoCanChangeMaps()
{
    int client = SPTest_ConnectClient("Alice");
    SPTest_SetClientFlags(client, ADMFLAG_CHANGEMAP);
    SPTest_SetConVar("tf_bot_quota", "3");

    SPTest_RunCommand(client, "sm_engipve_reload");

    SPTest_AssertConVar("tf_bot_quota", "16");
    SPTest_AssertMessage(client, MessageDest_Console, "[SM] Engineer PVE config was reloaded!");
}

public void Test_ReloadCommandIsRefusedToAdminsWithOtherFlags()
{
    int client = SPTest_ConnectClient("Alice");
    SPTest_SetClientFlags(client, ADMFLAG_KICK | ADMFLAG_BAN);
    SPTest_SetConVar("tf_bot_quota", "3");

    SPTest_RunCommand(client, "sm_engipve_reload");

    SPTest_AssertMessage(client, MessageDest_Console, "[SM] You do not have access to this command.");
    SPTest_AssertConVar("tf_bot_quota", "3");
}

//-------------------------------------------------------//
// Entities
//-------------------------------------------------------//

public void Test_RemovesEveryCleanupEntity()
{
    for (int i = 0; i < sizeof(g_szCleanupEntities); i++)
    {
        SPTest_CreateEntity(g_szCleanupEntities[i]);
    }

    SPTest_Wait();

    for (int i = 0; i < sizeof(g_szCleanupEntities); i++)
    {
        SPTest_AssertEntityDoesntExist(g_szCleanupEntities[i]);
    }
}

public void Test_KeepsOtherEntities()
{
    SPTest_CreateEntity("prop_dynamic");

    SPTest_Wait();

    SPTest_AssertEntityExists("prop_dynamic");
}

public void Test_BotsRemoveSappersInOneHit()
{
    int bot = SPTest_ConnectClient("bot", ClientKind_Bot);
    ChangeClientTeam(bot, view_as<int>(TFTeam_Bots));
    int sapper = SPTest_CreateEntity("obj_attachment_sapper");

    SPTest_AssertFloatEquals(9999.0, SPTest_DamageEntity(sapper, bot, 25.0));
}

public void Test_HumansCannotDamageSappers()
{
    int human = SPTest_ConnectClient("Alice");
    ChangeClientTeam(human, view_as<int>(TFTeam_Humans));
    int sapper = SPTest_CreateEntity("obj_attachment_sapper");

    SPTest_AssertFloatEquals(0.0, SPTest_DamageEntity(sapper, human, 25.0));
}

//-------------------------------------------------------//
// Clients and teams
//-------------------------------------------------------//

public void Test_BotsAreRenamedAndMovedToRed()
{
    int bot = SPTest_ConnectClient("bot", ClientKind_Bot);

    SPTest_Advance(0.2);

    char name[MAX_NAME_LENGTH];
    GetClientName(bot, name, sizeof(name));
    SPTest_AssertStrEquals("Uncle Brain", name);
    SPTest_AssertEquals(TFTeam_Bots, TF2_GetClientTeam(bot));
}

public void Test_BotNamesRotateThroughTheConfig()
{
    int first  = SPTest_ConnectClient("bot", ClientKind_Bot);
    int second = SPTest_ConnectClient("bot", ClientKind_Bot);

    SPTest_Advance(0.2);

    char name[MAX_NAME_LENGTH];
    GetClientName(first, name, sizeof(name));
    SPTest_AssertStrEquals("Uncle Brain", name);
    GetClientName(second, name, sizeof(name));
    SPTest_AssertStrEquals("Uncle Lane", name);
}

public void Test_BotNamesWrapAroundAfterTheLastOne()
{
    int bots[18];
    for (int i = 0; i < sizeof(bots); i++)
    {
        bots[i] = SPTest_ConnectClient("bot", ClientKind_Bot);
    }

    SPTest_Advance(0.2);

    char name[MAX_NAME_LENGTH];
    GetClientName(bots[17], name, sizeof(name));
    SPTest_AssertStrEquals("Uncle Brain", name);
}

public void Test_HumansAreNotMovedOnConnect()
{
    int client = SPTest_ConnectClient("Alice");

    SPTest_Advance(0.2);

    SPTest_AssertNotCalled("ChangeClientTeam(");
    SPTest_AssertEquals(TFTeam_Unassigned, TF2_GetClientTeam(client));
}

public void Test_RejectsHumansWhenNoHumanSlotIsLeft()
{
    // 33 slots minus 31 bots leaves 2 for humans.
    SPTest_SetConVar("tf_bot_quota", "31");
    SPTest_ConnectClient("Alice");
    SPTest_ConnectClient("Bob");
    SPTest_ConnectClient("Carol");

    char reason[255];
    SPTest_Assert(!OnClientConnect(4, reason, sizeof(reason)), "expected the client to be rejected");
    SPTest_AssertStrEquals("[1000 Engis] No more human slots are available, sorry :C", reason);
}

public void Test_BotsDoNotTakeHumanSlots()
{
    SPTest_SetConVar("tf_bot_quota", "31");
    for (int i = 0; i < 5; i++)
    {
        SPTest_ConnectClient("bot", ClientKind_Bot);
    }

    char reason[255];
    SPTest_Assert(OnClientConnect(6, reason, sizeof(reason)), "expected the client to be accepted");
}

public void Test_JoiningRedSendsTheHumanToBlue()
{
    int client = SPTest_ConnectClient("Alice");

    SPTest_RunCommand(client, "jointeam red");

    SPTest_AssertCalled("ClientCommand(1, \"jointeam blue\")");
}

public void Test_JoiningBlueOrSpectatorIsAllowed()
{
    int client = SPTest_ConnectClient("Alice");

    SPTest_RunCommand(client, "jointeam blue");
    SPTest_RunCommand(client, "jointeam spectate");
    SPTest_RunCommand(client, "jointeam Spectator");
    SPTest_RunCommand(client, "jointeam spec");

    SPTest_AssertNotCalled("ClientCommand(");
}

public void Test_AutoTeamSendsTheHumanToBlue()
{
    int client = SPTest_ConnectClient("Alice");

    SPTest_RunCommand(client, "autoteam");

    SPTest_AssertCalled("ClientCommand(1, \"jointeam blue\")");
}

public void Test_BecomeEngiBotMovesTheCallerToRed()
{
    int client = SPTest_ConnectClient("Alice");
    SPTest_SetClientFlags(client, ADMFLAG_ROOT);

    SPTest_RunCommand(client, "sm_becomeengibot");

    SPTest_AssertEquals(TFTeam_Bots, TF2_GetClientTeam(client));
    SPTest_AssertMessage(client, MessageDest_Center, "You are now an Engineer bot!");
}

public void Test_BecomeEngiBotNeedsRootAccess()
{
    int client = SPTest_ConnectClient("Alice");

    SPTest_RunCommand(client, "sm_becomeengibot");

    SPTest_AssertMessage(client, MessageDest_Console, "[SM] You do not have access to this command.");
    SPTest_AssertNotCalled("ChangeClientTeam(");
}

public void Test_BecomeEngiBotIsRefusedToAdminsWithoutRoot()
{
    int client = SPTest_ConnectClient("Alice");
    SPTest_SetClientFlags(client, ADMFLAG_GENERIC | ADMFLAG_CHANGEMAP | ADMFLAG_CHEATS);

    SPTest_RunCommand(client, "sm_becomeengibot");

    SPTest_AssertMessage(client, MessageDest_Console, "[SM] You do not have access to this command.");
    SPTest_AssertEquals(TFTeam_Unassigned, TF2_GetClientTeam(client));
}

//-------------------------------------------------------//
// Deaths and rounds
//-------------------------------------------------------//

public void Test_DeadBotsRespawnShortlyAfter()
{
    int bot = SPTest_ConnectClient("bot", ClientKind_Bot);

    FirePlayerDeath(bot);
    SPTest_AssertNotCalled("TF2_RespawnPlayer(");
    SPTest_Advance(0.2);

    SPTest_AssertCalled("TF2_RespawnPlayer(1)");
}

public void Test_DeadHumansAreNotRespawned()
{
    int client = SPTest_ConnectClient("Alice");

    FirePlayerDeath(client);
    SPTest_Advance(0.2);

    SPTest_AssertNotCalled("TF2_RespawnPlayer(");
}

public void Test_BotsStayDeadAfterTheRoundIsWon()
{
    int bot = SPTest_ConnectClient("bot", ClientKind_Bot);
    FireRoundWin(true);

    FirePlayerDeath(bot);
    SPTest_Advance(0.2);

    SPTest_AssertNotCalled("TF2_RespawnPlayer(");
}

public void Test_BotsRespawnAfterTheRoundIsWonWhenEnabled()
{
    SPTest_SetConVar("sm_engipve_respawn_bots_on_round_end", "1");
    int bot = SPTest_ConnectClient("bot", ClientKind_Bot);
    FireRoundWin(true);

    FirePlayerDeath(bot);
    SPTest_Advance(0.2);

    SPTest_AssertCalled("TF2_RespawnPlayer(1)");
}

public void Test_BotsRespawnAgainOnceTheNextRoundStarts()
{
    int bot = SPTest_ConnectClient("bot", ClientKind_Bot);
    FireRoundWin(true);
    FireRoundStart(true);

    FirePlayerDeath(bot);
    SPTest_Advance(0.2);

    SPTest_AssertCalled("TF2_RespawnPlayer(1)");
}

//-------------------------------------------------------//
// Bot loadout
//-------------------------------------------------------//

public void Test_BotsGetEveryConfigCosmetic()
{
    DefineConfigWeapons();
    int bot = ConnectAs("bot", TFClass_Engineer, ClientKind_Bot);

    FireInventoryApplication(bot);

    SPTest_AssertEntityCount("tf_wearable", 3);
    SPTest_AssertEquals(3, SPTest_CountCalls("SDKCall("));

    int hat = FindEntityByClassname(-1, "tf_wearable");
    SPTest_AssertEquals(30539, GetEntProp(hat, Prop_Send, "m_iItemDefinitionIndex"));
    SPTest_AssertEquals(bot, GetEntPropEnt(hat, Prop_Send, "m_hOwnerEntity"));
    SPTest_AssertFloatEquals(15132390.0, TF2AttribFake_Get(hat, "set item tint RGB"));
}

public void Test_BotsGetPlayerAttributesFromTheConfig()
{
    DefineConfigWeapons();
    int bot = ConnectAs("bot", TFClass_Engineer, ClientKind_Bot);

    FireInventoryApplication(bot);

    SPTest_AssertFloatEquals(500.0, TF2AttribFake_Get(bot, "metal regen"));
    SPTest_AssertFloatEquals(2.5, TF2AttribFake_Get(bot, "maxammo metal increased"));
    SPTest_AssertFloatEquals(60.0, TF2AttribFake_Get(bot, "max health additive bonus"));
    SPTest_AssertFloatEquals(10.0, TF2AttribFake_Get(bot, "mod teleporter cost"));
}

public void Test_BotsGetARandomPrimaryFromTheConfig()
{
    DefineConfigWeapons();
    int bot = ConnectAs("bot", TFClass_Engineer, ClientKind_Bot);

    SPTest_ForceRandomInt(1);    // the second primary: the Widowmaker
    FireInventoryApplication(bot);

    int primary = GetPlayerWeaponSlot(bot, TFWeaponSlot_Primary);
    SPTest_AssertEquals(WEAPON_WIDOWMAKER, GetEntProp(primary, Prop_Send, "m_iItemDefinitionIndex"));
}

public void Test_BotsGetTheShotgunMadeForEngineers()
{
    DefineConfigWeapons();
    int bot = ConnectAs("bot", TFClass_Engineer, ClientKind_Bot);

    SPTest_ForceRandomInt(0);    // the first primary: the multi-class Shotgun
    FireInventoryApplication(bot);

    int primary = GetPlayerWeaponSlot(bot, TFWeaponSlot_Primary);
    char classname[64];
    GetEntityClassname(primary, classname, sizeof(classname));
    SPTest_AssertStrEquals("tf_weapon_shotgun_primary", classname);
}

public void Test_BotsGetTheWrenchWithItsAttributes()
{
    DefineConfigWeapons();
    int bot = ConnectAs("bot", TFClass_Engineer, ClientKind_Bot);

    SPTest_ForceRandomInt(0);     // primary
    SPTest_ForceRandomInt(0);     // melee
    SPTest_ForceRandomInt(50);    // no Golden Pan
    FireInventoryApplication(bot);

    int melee = GetPlayerWeaponSlot(bot, TFWeaponSlot_Melee);
    SPTest_AssertEquals(WEAPON_WRENCH, GetEntProp(melee, Prop_Send, "m_iItemDefinitionIndex"));
    SPTest_AssertFloatEquals(0.6, TF2AttribFake_Get(melee, "fire rate bonus"));
}

public void Test_BotsSometimesGetTheGoldenPan()
{
    DefineConfigWeapons();
    int bot = ConnectAs("bot", TFClass_Engineer, ClientKind_Bot);

    SPTest_ForceRandomInt(0);    // primary
    SPTest_ForceRandomInt(0);    // melee
    SPTest_ForceRandomInt(0);    // the 1% roll
    FireInventoryApplication(bot);

    int melee = GetPlayerWeaponSlot(bot, TFWeaponSlot_Melee);
    SPTest_AssertEquals(GOLDEN_PAN_DEFID, GetEntProp(melee, Prop_Send, "m_iItemDefinitionIndex"));
    SPTest_Assert(TF2AttribFake_Has(melee, "item style override"), "expected the Golden Pan style");
}

public void Test_BotWeaponsGetAProfessionalKillstreak()
{
    DefineConfigWeapons();
    int bot = ConnectAs("bot", TFClass_Engineer, ClientKind_Bot);

    SPTest_ForceRandomInt(0);       // primary
    SPTest_ForceRandomInt(0);       // melee
    SPTest_ForceRandomInt(50);      // no Golden Pan
    SPTest_ForceRandomInt(2004);    // primary sheen
    SPTest_ForceRandomInt(5);       // primary effect
    FireInventoryApplication(bot);

    int primary = GetPlayerWeaponSlot(bot, TFWeaponSlot_Primary);
    SPTest_AssertFloatEquals(3.0, TF2AttribFake_Get(primary, "killstreak tier"));
    SPTest_AssertFloatEquals(2004.0, TF2AttribFake_Get(primary, "killstreak effect"));
    SPTest_AssertFloatEquals(5.0, TF2AttribFake_Get(primary, "killstreak idleeffect"));

    int melee = GetPlayerWeaponSlot(bot, TFWeaponSlot_Melee);
    SPTest_AssertFloatEquals(3.0, TF2AttribFake_Get(melee, "killstreak tier"));
}

public void Test_HumansKeepTheirOwnLoadout()
{
    int client = ConnectAs("Alice", TFClass_Engineer);

    FireInventoryApplication(client);

    SPTest_AssertEntityDoesntExist("tf_wearable");
    SPTest_Assert(!TF2AttribFake_Has(client, "metal regen"), "expected no bot attributes on a human");
}

//-------------------------------------------------------//
// Spy capture blocking
//-------------------------------------------------------//

public void Test_SpiesCannotCaptureRightAfterAPointIsCaptured()
{
    SPTest_SetConVar("tf_gamemode_cp", "1");
    int spy = ConnectAs("Alice", TFClass_Spy);

    FirePointCaptured();

    SPTest_AssertFloatEquals(-1.0, TF2AttribFake_Get(spy, "increase player capture value"));
    SPTest_AssertMessage(spy, MessageDest_Hint, "Capturing points is not allowed for Spies for the next 20.00 seconds");
}

public void Test_OtherClassesCanStillCapture()
{
    SPTest_SetConVar("tf_gamemode_cp", "1");
    int engineer = ConnectAs("Alice", TFClass_Engineer);

    FirePointCaptured();

    SPTest_Assert(!TF2AttribFake_Has(engineer, "increase player capture value"), "expected an engineer to keep capturing");
}

public void Test_SpiesCanCaptureAgainOnceTheBlockEnds()
{
    SPTest_SetConVar("tf_gamemode_cp", "1");
    int spy = ConnectAs("Alice", TFClass_Spy);
    FirePointCaptured();

    SPTest_Advance(19.0);
    SPTest_Assert(TF2AttribFake_Has(spy, "increase player capture value"), "expected the block to still hold");
    SPTest_Advance(1.5);

    SPTest_Assert(!TF2AttribFake_Has(spy, "increase player capture value"), "expected the block to end");
}

public void Test_SpiesStayBlockedAfterResupplying()
{
    SPTest_SetConVar("tf_gamemode_cp", "1");
    int spy = ConnectAs("Alice", TFClass_Spy);
    FirePointCaptured();

    FireInventoryApplication(spy);

    SPTest_AssertFloatEquals(-1.0, TF2AttribFake_Get(spy, "increase player capture value"));
}

public void Test_ResupplyingOutsideTheBlockRestoresCapturing()
{
    int spy = ConnectAs("Alice", TFClass_Spy);
    TF2Attrib_SetByName(spy, "increase player capture value", -1.0);

    FireInventoryApplication(spy);

    SPTest_Assert(!TF2AttribFake_Has(spy, "increase player capture value"), "expected capturing to be restored");
}

public void Test_SpiesAreNotBlockedOutsideControlPointMaps()
{
    int spy = ConnectAs("Alice", TFClass_Spy);

    FirePointCaptured();

    SPTest_Assert(!TF2AttribFake_Has(spy, "increase player capture value"), "expected no block outside CP maps");
}

public void Test_SpiesAreNotBlockedWhenTheBlockTimeIsZero()
{
    SPTest_SetConVar("tf_gamemode_cp", "1");
    SPTest_SetConVar("sm_engipve_spy_capblock_time", "0");
    int spy = ConnectAs("Alice", TFClass_Spy);

    FirePointCaptured();

    SPTest_Assert(!TF2AttribFake_Has(spy, "increase player capture value"), "expected no block");
}

//-------------------------------------------------------//
// Round timer
//-------------------------------------------------------//

public void Test_RoundTimerCountsUpOnceSetupEnds()
{
    int timer = SPTest_CreateEntity("team_round_timer");
    FireSetupFinished();

    SPTest_Advance(5.0);

    SPTest_AssertEntityInput(timer, "SetMaxTime", "4");
    SPTest_AssertEntityInput(timer, "SetTime", "4");
    SPTest_AssertEntityInput(timer, "Pause");
}

public void Test_RoundTimerIsLeftAloneDuringSetup()
{
    SPTest_CreateEntity("team_round_timer");

    SPTest_Advance(5.0);

    SPTest_AssertNotCalled("AcceptEntityInput(");
    SPTest_AssertEquals(false, g_bIsRoundActive);
}

public void Test_RoundTimerStopsWhenTheRoundIsWon()
{
    int timer = SPTest_CreateEntity("team_round_timer");
    FireSetupFinished();
    SPTest_Advance(2.0);
    FireRoundWin(true);

    SPTest_Advance(10.0);

    SPTest_AssertEntityInput(timer, "SetTime", "1");
    SPTest_Assert(GetGameTime() > 10.0);
    SPTest_AssertEquals(false, g_bIsRoundActive);
}

public void Test_RoundTimerCarriesOverBetweenStages()
{
    int timer = SPTest_CreateEntity("team_round_timer");
    FireSetupFinished();
    SetEntPropFloat(timer, Prop_Send, "m_flTimeRemaining", 100.0);
    FireRoundWin(false);
    FireRoundStart(false);
    FireSetupFinished();

    SPTest_Advance(1.0);

    SPTest_AssertEntityInput(timer, "SetTime", "100");
}

public void Test_RoundTimerStartsOverOnAFullReset()
{
    int timer = SPTest_CreateEntity("team_round_timer");
    FireSetupFinished();
    SetEntPropFloat(timer, Prop_Send, "m_flTimeRemaining", 100.0);
    FireRoundWin(false);
    FireRoundStart(true);
    FireSetupFinished();

    SPTest_Advance(1.0);

    SPTest_AssertEntityInput(timer, "SetTime", "0");
}

//-------------------------------------------------------//
// Detours
//-------------------------------------------------------//

public void Test_BuildingGibsAreSkipped()
{
    any unused;
    int sentry = SPTest_CreateEntity("obj_sentrygun");

    SPTest_AssertEquals(MRES_Supercede, SPTest_CallDetour("CBaseObject::CreateObjectGibs", unused, sentry));
}

public void Test_BuildingGibsAreKeptWhenCleanupIsOff()
{
    any unused;
    SPTest_SetConVar("sm_engipve_clear_gibs", "0");
    int sentry = SPTest_CreateEntity("obj_sentrygun");

    SPTest_AssertEquals(MRES_Ignored, SPTest_CallDetour("CBaseObject::CreateObjectGibs", unused, sentry));
}

public void Test_AmmoPacksAreNotDropped()
{
    any unused;
    int bot = SPTest_ConnectClient("bot", ClientKind_Bot);
    ChangeClientTeam(bot, view_as<int>(TFTeam_Bots));

    SPTest_AssertEquals(MRES_Supercede, SPTest_CallDetour("CTFPlayer::DropAmmoPack", unused, bot, 0, false, false));
}

public void Test_AmmoPacksDropWhenCleanupIsOff()
{
    any unused;
    SPTest_SetConVar("sm_engipve_clear_gibs", "0");
    int bot = SPTest_ConnectClient("bot", ClientKind_Bot);

    SPTest_AssertEquals(MRES_Ignored, SPTest_CallDetour("CTFPlayer::DropAmmoPack", unused, bot, 0, false, false));
}

public void Test_HumansCanBuildInTheirRespawnRoom()
{
    any unused, within = true;
    int room = CreateTriggerOfTeam(TFTeam_Humans);

    // The game checks respawn rooms while EstimateValidBuildPos runs, between its pre and post callbacks.
    Detour_EstimateValidBuildPos(Address_Null, null, null);

    SPTest_AssertEquals(MRES_Supercede, CallPointIsWithin(room, within));
    SPTest_AssertEquals(false, within);
}

public void Test_BotRespawnRoomsStillBlockBuilding()
{
    any unused, within;
    int room = CreateTriggerOfTeam(TFTeam_Bots);

    Detour_EstimateValidBuildPos(Address_Null, null, null);

    SPTest_AssertEquals(MRES_Ignored, CallPointIsWithin(room, within));
}

public void Test_RespawnRoomChecksOutsideBuildingAreUntouched()
{
    any unused, within;
    int room = CreateTriggerOfTeam(TFTeam_Humans);

    SPTest_AssertEquals(MRES_Ignored, CallPointIsWithin(room, within), "before building");
    SPTest_CallDetour("EstimateValidBuildPos", unused, Address_Null);    // pre and post: building is over
    SPTest_AssertEquals(MRES_Ignored, CallPointIsWithin(room, within));
}

public void Test_RespawnRoomBuildingCanBeTurnedOff()
{
    any unused, within;
    SPTest_SetConVar("sm_engipve_allow_respawnroom_build", "0");
    int room = CreateTriggerOfTeam(TFTeam_Humans);

    Detour_EstimateValidBuildPos(Address_Null, null, null);

    SPTest_AssertEquals(MRES_Ignored, CallPointIsWithin(room, within));
}

public void Test_EnclosureBlueSpawnIsRaisedWhileTheNavMeshIsBuilt()
{
    SPTest_StartMap("pl_enclosure_final");
    int spawn = SPTest_CreateEntity("info_player_teamspawn");
    SetEntPropString(spawn, Prop_Data, "m_iszRoundBlueSpawn", "mspl_round_2");
    SetEntProp(spawn, Prop_Send, "m_iTeamNum", 3);
    float origin[3] = { 10.0, 20.0, 30.0 };
    SetEntPropVector(spawn, Prop_Data, "m_vecAbsOrigin", origin);

    CTFNavMesh_ComputeIncursionDistance();
    GetEntPropVector(spawn, Prop_Data, "m_vecAbsOrigin", origin);
    SPTest_AssertFloatEquals(78.0, origin[2], _, "while computing");

    CTFNavMesh_ComputeIncursionDistance_Post();
    GetEntPropVector(spawn, Prop_Data, "m_vecAbsOrigin", origin);
    SPTest_AssertFloatEquals(30.0, origin[2], _, "afterwards");
}

public void Test_EnclosureFixLeavesOtherSpawnsAlone()
{
    SPTest_StartMap("pl_enclosure_final");
    int spawn = SPTest_CreateEntity("info_player_teamspawn");
    SetEntPropString(spawn, Prop_Data, "m_iszRoundBlueSpawn", "mspl_round_1");
    SetEntProp(spawn, Prop_Send, "m_iTeamNum", 3);
    float origin[3] = { 10.0, 20.0, 30.0 };
    SetEntPropVector(spawn, Prop_Data, "m_vecAbsOrigin", origin);

    CTFNavMesh_ComputeIncursionDistance();

    GetEntPropVector(spawn, Prop_Data, "m_vecAbsOrigin", origin);
    SPTest_AssertFloatEquals(30.0, origin[2]);
}

public void Test_EnclosureFixOnlyAppliesOnEnclosure()
{
    int spawn = SPTest_CreateEntity("info_player_teamspawn");
    SetEntPropString(spawn, Prop_Data, "m_iszRoundBlueSpawn", "mspl_round_2");
    SetEntProp(spawn, Prop_Send, "m_iTeamNum", 3);
    float origin[3] = { 10.0, 20.0, 30.0 };
    SetEntPropVector(spawn, Prop_Data, "m_vecAbsOrigin", origin);

    CTFNavMesh_ComputeIncursionDistance();

    GetEntPropVector(spawn, Prop_Data, "m_vecAbsOrigin", origin);
    SPTest_AssertFloatEquals(30.0, origin[2]);
}

//-------------------------------------------------------//
// Coverage additions
//-------------------------------------------------------//

public void Test_SourceTVIsNotTreatedAsABot()
{
    int tv = SPTest_ConnectClient("SourceTV", ClientKind_SourceTV);

    SPTest_Advance(0.2);

    char name[MAX_NAME_LENGTH];
    GetClientName(tv, name, sizeof(name));
    SPTest_AssertStrEquals("SourceTV", name);
    SPTest_AssertNotCalled("ChangeClientTeam(");
}

public void Test_ASecondCaptureDoesNotRestartTheBlock()
{
    SPTest_SetConVar("tf_gamemode_cp", "1");
    int spy = ConnectAs("Alice", TFClass_Spy);
    FirePointCaptured();
    SPTest_Advance(10.0);

    FirePointCaptured();
    SPTest_Advance(10.5);

    SPTest_Assert(!TF2AttribFake_Has(spy, "increase player capture value"), "expected the first block to end on time");
}

public void Test_TeamSwitchingIsDisabled()
{
    int client = SPTest_ConnectClient("Alice");

    // A gamerules virtual hook, which SPTest_CallDetour does not drive: call the callback as DHooks would.
    SPTest_AssertEquals(MRES_Supercede, CTFGameRules_HandleSwitchTeams(0, null));
    SPTest_AssertMessage(client, MessageDest_Chat, "Team switching is disabled.");
}

public void Test_BotWeaponsKeepTheAccountOfTheWeaponTheyReplace()
{
    DefineConfigWeapons();
    int bot = ConnectAs("bot", TFClass_Engineer, ClientKind_Bot);
    int oldWeapon = CreateEntityByName("tf_weapon_shotgun_primary");
    SetEntProp(oldWeapon, Prop_Send, "m_iItemDefinitionIndex", WEAPON_SHOTGUN);
    SetEntProp(oldWeapon, Prop_Send, "m_iAccountID", 1234);
    DispatchSpawn(oldWeapon);
    EquipPlayerWeapon(bot, oldWeapon);

    SPTest_ForceRandomInt(1);    // the Widowmaker
    FireInventoryApplication(bot);

    int primary = GetPlayerWeaponSlot(bot, TFWeaponSlot_Primary);
    SPTest_AssertEquals(WEAPON_WIDOWMAKER, GetEntProp(primary, Prop_Send, "m_iItemDefinitionIndex"));
    SPTest_AssertEquals(1234, GetEntProp(primary, Prop_Send, "m_iAccountID"));
}

public void Test_BotsGetASecondaryWhenTheConfigHasOne()
{
    DefineConfigWeapons();
    TF2EconFake_DefineItem(WEAPON_WRANGLER, "tf_weapon_laser_pointer");
    SPTest_DefineItem(WEAPON_WRANGLER, TFWeaponSlot_Secondary);
    LoadWeaponsFromString("\"Weapons\" { \"Secondary\" { \"Weapon\" \"140\" } }");
    int bot = ConnectAs("bot", TFClass_Engineer, ClientKind_Bot);

    FireInventoryApplication(bot);

    SPTest_AssertEquals(1, g_hSecondaryWeapons.Length);
    int secondary = GetPlayerWeaponSlot(bot, TFWeaponSlot_Secondary);
    SPTest_AssertEquals(WEAPON_WRANGLER, GetEntProp(secondary, Prop_Send, "m_iItemDefinitionIndex"));
}

public void Test_WeaponsMissingFromAReloadedConfigAreCleared()
{
    LoadWeaponsFromString("\"Weapons\" { \"Secondary\" { \"Weapon\" \"140\" } }");

    SPTest_AssertEquals(INVALID_HANDLE, g_hPrimaryWeapons);
    SPTest_AssertEquals(INVALID_HANDLE, g_hMeleeWeapons);
    SPTest_AssertEquals(1, g_hSecondaryWeapons.Length);
}

public void Test_BotsResupplyAfterAReloadDropsAWeaponSlot()
{
    DefineConfigWeapons();
    TF2EconFake_DefineItem(WEAPON_WRANGLER, "tf_weapon_laser_pointer");
    SPTest_DefineItem(WEAPON_WRANGLER, TFWeaponSlot_Secondary);
    LoadWeaponsFromString("\"Weapons\" { \"Secondary\" { \"Weapon\" \"140\" } }");
    int bot = ConnectAs("bot", TFClass_Engineer, ClientKind_Bot);

    FireInventoryApplication(bot);

    SPTest_AssertEquals(-1, GetPlayerWeaponSlot(bot, TFWeaponSlot_Primary), "no primary is configured any more");
    int secondary = GetPlayerWeaponSlot(bot, TFWeaponSlot_Secondary);
    SPTest_AssertEquals(WEAPON_WRANGLER, GetEntProp(secondary, Prop_Send, "m_iItemDefinitionIndex"));
}

public void Test_BotsKeepTheirNameWhenNoNamesAreConfigured()
{
    KeyValues kv = new KeyValues("Names");
    Config_LoadNamesFromKV(kv);
    delete kv;
    int bot = SPTest_ConnectClient("bot", ClientKind_Bot);

    SPTest_Advance(0.2);

    char name[MAX_NAME_LENGTH];
    GetClientName(bot, name, sizeof(name));
    SPTest_AssertStrEquals("bot", name);
    SPTest_AssertEquals(TFTeam_Bots, TF2_GetClientTeam(bot));
}

public void Test_RoundTimerUpdatesAreSkippedOnMapsWithoutATimer()
{
    FireSetupFinished();

    SPTest_Advance(2.0);

    SPTest_AssertEquals(true, g_bIsRoundActive);
    SPTest_AssertNotCalled("AcceptEntityInput(");
}

public void Test_SappersAreNotInstaRemovedWhenDisabled()
{
    SPTest_SetConVar("sm_engipve_bot_sapper_insta_remove", "0");
    int bot = SPTest_ConnectClient("bot", ClientKind_Bot);
    ChangeClientTeam(bot, view_as<int>(TFTeam_Bots));
    int sapper = SPTest_CreateEntity("obj_attachment_sapper");

    SPTest_AssertFloatEquals(0.0, SPTest_DamageEntity(sapper, bot, 25.0));
}

public void Test_BotRagdollsAreSkipped()
{
    int bot = SPTest_ConnectClient("bot", ClientKind_Bot);
    ChangeClientTeam(bot, view_as<int>(TFTeam_Bots));

    SPTest_AssertEquals(MRES_Supercede, CallCreateRagdollEntity(bot));
}

public void Test_HumanRagdollsAreKept()
{
    int human = SPTest_ConnectClient("Alice");
    ChangeClientTeam(human, view_as<int>(TFTeam_Humans));

    SPTest_AssertEquals(MRES_Ignored, CallCreateRagdollEntity(human));
}

public void Test_BotRagdollsAreKeptWhenCleanupIsOff()
{
    SPTest_SetConVar("sm_engipve_clear_gibs", "0");
    int bot = SPTest_ConnectClient("bot", ClientKind_Bot);
    ChangeClientTeam(bot, view_as<int>(TFTeam_Bots));

    SPTest_AssertEquals(MRES_Ignored, CallCreateRagdollEntity(bot));
}

public void Test_EndingASpyBlockThatIsNotRunningLeavesCapturingAlone()
{
    int spy = ConnectAs("Alice", TFClass_Spy);
    TF2Attrib_SetByName(spy, "increase player capture value", -1.0);

    PVE_EndSpyBlocking();

    SPTest_AssertFloatEquals(-1.0, TF2AttribFake_Get(spy, "increase player capture value"));
}
