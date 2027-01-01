#pragma semicolon 1
#pragma newdecls required

#define BASE_NEXT_LEVEL_XP 150.0

int g_iSurvivorCount = 1;

int g_iSaveDataItem[MAX_INVENTORIES][MAX_ITEMS];
int g_iSaveDataLevel[MAX_INVENTORIES] = {1, ...};
int g_iSaveDataEquipmentItem[MAX_INVENTORIES];
int g_iSaveDataGivenItems[MAX_INVENTORIES];
int g_iSaveDataAbsenceCount[MAX_INVENTORIES];
int g_iSaveDataCompletedStages[MAX_INVENTORIES];
float g_flSaveDataXP[MAX_INVENTORIES];
float g_flSaveDataTotalXP[MAX_INVENTORIES];
float g_flSaveDataNextLevelXP[MAX_INVENTORIES] = {BASE_NEXT_LEVEL_XP, ...};
bool g_bSaveDataSlotClaimed[MAX_INVENTORIES];
bool g_bSaveDataSlotPresentAtStart[MAX_INVENTORIES];
float g_flSaveDataBenchCredit[MAX_INVENTORIES];
float g_flSaveDataMetalCredit[MAX_INVENTORIES][3];
int g_iSaveDataMetalDropped[MAX_INVENTORIES];
int g_iSaveDataMetalStage[MAX_INVENTORIES];

int g_iSurvivorBaseHealth[TF_CLASSES];
float g_flSurvivorMaxSpeed[TF_CLASSES];
int g_iSurvivorMinionHealth[TF_CLASSES];
float g_flSurvivorMinionSpeed[TF_CLASSES];
int g_iSurvivorMinionWeaponCount[TF_CLASSES];
int g_iSurvivorMinionWeaponIndex[TF_CLASSES][8];
char g_szSurvivorMinionWeaponClass[TF_CLASSES][8][128];
char g_szSurvivorMinionWeaponAttributes[TF_CLASSES][8][MAX_ATTRIBUTE_STRING_LENGTH];
bool g_bSurvivorMinionWeaponStaticAttrs[TF_CLASSES][8];
char g_szSurvivorAttributes[TF_CLASSES][MAX_ATTRIBUTE_STRING_LENGTH];
StringMap g_hPlayerSteamIDToInventoryIndex;
StringMap g_hPlayerNameToInventoryIndex;

void LoadSurvivorStats()
{
	KeyValues survivorKey = CreateKeyValues("survivors");
	char config[PLATFORM_MAX_PATH];
	BuildPath(Path_SM, config, sizeof(config), "%s/%s", ConfigPath, SurvivorConfig);
	if (!survivorKey.ImportFromFile(config))
	{
		delete survivorKey;
		ThrowError("File %s does not exist", config);
	}
	
	TFClassType class;
	bool firstKey = true;
	char sectionName[32];
	
	for (int i = 0; i < TF_CLASSES; i++)
	{
		if (firstKey ? survivorKey.GotoFirstSubKey(false) : survivorKey.GotoNextKey(false))
		{
			survivorKey.GetSectionName(sectionName, sizeof(sectionName));
			if ((class = TF2_GetClass(sectionName)) != TFClass_Unknown)
			{
				g_iSurvivorBaseHealth[class] = survivorKey.GetNum("health", 450);
				g_flSurvivorMaxSpeed[class] = survivorKey.GetFloat("speed", 300.0);
				g_iSurvivorMinionHealth[class] = survivorKey.GetNum("minion_health", 375);
				g_flSurvivorMinionSpeed[class] = survivorKey.GetFloat("minion_speed", 360.0);
				survivorKey.GetString("attributes", g_szSurvivorAttributes[class], sizeof(g_szSurvivorAttributes[]));
				firstKey = false;
				if (survivorKey.JumpToKey("minion_weapons"))
				{
					g_iSurvivorMinionWeaponCount[class] = 0;
					bool firstKey2 = true;
					while (firstKey2 ? survivorKey.GotoFirstSubKey() : survivorKey.GotoNextKey())
					{
						firstKey2 = false;
						int count = g_iSurvivorMinionWeaponCount[class];
						g_iSurvivorMinionWeaponIndex[class][count] = survivorKey.GetNum("index");
						g_bSurvivorMinionWeaponStaticAttrs[class][count] = !asBool(survivorKey.GetNum("strip_attributes"));
						survivorKey.GetString("classname", g_szSurvivorMinionWeaponClass[class][count],
							sizeof(g_szSurvivorMinionWeaponClass[][]));
						survivorKey.GetString("attributes", g_szSurvivorMinionWeaponAttributes[class][count],
							sizeof(g_szSurvivorMinionWeaponAttributes[][]));

						if (survivorKey.JumpToKey("attributes"))
						{
							char key[128], val[128];
							for (int a = 1; a > 0; a++)
							{
								if (a == 1 && !survivorKey.GotoFirstSubKey(false))
								{
									break;
								}
								
								survivorKey.GetSectionName(key, sizeof(key));
								int id = AttributeNameToDefIndex(key);
								if (id != -1)
								{
									survivorKey.GetString(NULL_STRING, val, sizeof(val));
									if (a == 1)
									{
										Format(g_szSurvivorMinionWeaponAttributes[class][count], 
											sizeof(g_szSurvivorMinionWeaponAttributes[][]),
											"%s%d = %s", g_szSurvivorMinionWeaponAttributes[class][count], id, val);
									}
									else
									{
										Format(g_szSurvivorMinionWeaponAttributes[class][count], 
											sizeof(g_szSurvivorMinionWeaponAttributes[][]),
											"%s ; %d = %s", g_szSurvivorMinionWeaponAttributes[class][count], id, val);
									}
									
								}
								else
								{
									LogError("[LoadSurvivorStats] Invalid attribute '%s' in '%s'", key, config);
								}

								if (a >= 16)
								{
									LogError("[WARNING] Maximum number of attributes on a weapon exceeded (%s: %s)", 
										sectionName, sectionName);
								}
								
								if (!survivorKey.GotoNextKey(false))
								{
									survivorKey.GoBack();
									break;
								}
							}
							
							TrimString(g_szSurvivorMinionWeaponAttributes[class][count]);
							survivorKey.GoBack();
						}

						g_iSurvivorMinionWeaponCount[class]++;
					}

					survivorKey.GoBack();
				}
			}

			survivorKey.GoBack();
		}
	}
	
	delete survivorKey;
}

bool CreateSurvivors()
{
	if (!g_hPlayerSteamIDToInventoryIndex)
		g_hPlayerSteamIDToInventoryIndex = new StringMap();
	
	if (!g_hPlayerNameToInventoryIndex)
		g_hPlayerNameToInventoryIndex = new StringMap();
	
	int humanCount = GetPlayersOnTeam(TEAM_SURVIVOR, false, true) + GetPlayersOnTeam(TEAM_ENEMY, false, true);
	ArrayList survivorList = new ArrayList();
	for (int i = 1; i <= MaxClients; i++)
	{
		if (!IsClientInGame(i) || TF2_GetClientTeam(i) == TFTeam_Spectator || IsSpecBot(i))
			continue;
		
		if (humanCount > 1 && (AreClientCookiesCached(i) && !GetCookieBool(i, g_coBecomeSurvivor)))
		{
			if (!IsFakeClient(i))
				LogMessage("[Queue] %L opted out of being a Survivor (%d points)", i, RF2_GetSurvivorPoints(i));
			
			continue;
		}
			
		if (IsFakeClient(i))
		{
			if (!g_cvBotsCanBeSurvivor.BoolValue)
			{
				SilentlyKillPlayer(i);
				ChangeClientTeam(i, TEAM_ENEMY);
				continue;
			}
			else
			{
				SetEntProp(i, Prop_Send, "m_nBotSkill", TFBotSkill_Expert);
			}
		}
		
		if (IsAdminReserved(i))
		{
			LogMessage("[Queue] %L is holding a reserved slot, moved to spectator", i);
			RF2_PrintToChat(i, "%t", "AdminReservePenalty", GetTotalHumans(false), GetDesiredPlayerCap());
			SilentlyKillPlayer(i);
			ChangeClientTeam(i, 1);
			continue;
		}
		
		if (GetClientTeam(i) != TEAM_ENEMY)
		{
			if (IsPlayerAlive(i))
				SilentlyKillPlayer(i);
			
			ChangeClientTeam(i, TEAM_ENEMY);
		}
		
		survivorList.Push(i);
	}
	
	// sort by queue points
	survivorList.SortCustom(SortSurvivorListByPoints);
	int maxSurvivors = IsUnderworldAllSurvivors() ? MaxClients : g_cvMaxSurvivors.IntValue;
	LogSurvivorQueue(survivorList, maxSurvivors);
	if (survivorList.Length > maxSurvivors)
		survivorList.Resize(maxSurvivors);
	
	int survivorCount, client, index;
	for (int i = 0; i < survivorList.Length; i++)
	{
		client = survivorList.Get(i);
		index = survivorCount;
		g_iPlayerSurvivorIndex[client] = index;
		MakeSurvivor(client, index, !IsUnderworldAllSurvivors());
		survivorCount++;
		index = -1;
	}
	
	g_iSurvivorCount = survivorCount;
	delete survivorList;
	if (g_bGameInitialized && g_cvPlayerAbsenceLimit.IntValue > 0 && !IsInUnderworld())
	{
		RunAbsenceCheck();
	}
	
	return survivorCount > 0;
}

void LogSurvivorQueue(ArrayList list, int maxSurvivors)
{
	LogMessage("[Queue] Stage %d: %d candidates for %d Survivor slots", g_iCurrentStage, list.Length, maxSurvivors);
	for (int i = 0; i < list.Length; i++)
	{
		int client = list.Get(i);
		LogMessage("[Queue] %d. %L, %d points%s%s%s -> %s", i+1, client, RF2_GetSurvivorPoints(client),
			IsFakeClient(client) ? ", bot" : "",
			IsPlayerAFK(client) ? ", AFK" : "",
			AreClientCookiesCached(client) ? "" : ", cookies not cached",
			i < maxSurvivors ? "Survivor" : "not picked");
	}
}

void MakeSurvivor(int client, int index, bool resetPoints=true, bool loadInventory=true)
{
	if (resetPoints)
		RF2_SetSurvivorPoints(client, 0);
	
	// Player is probably still on the class select screen, so we need to kick them out by giving them a random class.
	if (TF2_GetPlayerClass(client) == TFClass_Unknown)
	{
		TF2_SetPlayerClass(client, view_as<TFClassType>(GetRandomInt(1, 9)));
	}
	
	ResetAFKTime(client);
	SetVariantString("");
	AcceptEntityInput(client, "SetCustomModel"); // In case this was from the command or otherwise, clear our custom model
	TFClassType class = TF2_GetPlayerClass(client);
	g_iPlayerSurvivorIndex[client] = index;
	g_iPlayerBaseHealth[client] = g_iSurvivorBaseHealth[class];
	g_flPlayerMaxSpeed[client] = g_flSurvivorMaxSpeed[class];
	TF2Attrib_RemoveAll(client);
	SetClassAttributes(client);

	if (IsPlayerAlive(client))
		SilentlyKillPlayer(client);
	
	if (GetClientTeam(client) != TEAM_SURVIVOR)
		ChangeClientTeam(client, TEAM_SURVIVOR);

	TF2_RemoveAllWeapons(client);
	TF2_RemoveAllWearables(client);
	TF2_RespawnPlayer(client);
	TF2_AddCondition(client, TFCond_UberchargedCanteen, 5.0);
	SetEntProp(client, Prop_Send, "m_bGlowEnabled", true);
	g_flPlayerTimeSinceLastItemPickup[client] = GetTickedTime();
	if (GetPlayerWeaponSlot(client, WeaponSlot_Melee) == INVALID_ENT)
	{
		TF2_RespawnPlayer(client);
	}
	
	if (IsFakeClient(client))
	{
		TFBot(client).AddFlag(TFBOTFLAG_SCAVENGER);
	}

	if (loadInventory)
	{
		int invIndex = PickInventoryIndex(client);
		g_iPlayerInventoryIndex[client] = invIndex;	
		if (!g_bGameInitialized)
		{
			g_bSaveDataSlotPresentAtStart[invIndex] = true;
		}
		
		// likely a mid-game join, so get us up to speed
		int totalInvs = imax(1, GetTotalClaimedInventories());
		int itemsToGive = (GetTotalSurvivorItems() / totalInvs) - GetTotalSurvivorItems(invIndex);
		itemsToGive += 3 * g_iStagesCompleted;
		const int collectorLimit = 10;
		int collectorItems;
		itemsToGive -= g_iSaveDataGivenItems[invIndex];
		if (g_bGameInitialized && itemsToGive > 0 && !g_bSaveDataSlotClaimed[invIndex])
		{
			// if we join in a game and our inventory is empty, get us up to speed
			float highestXp = GetHighestSurvivorXP();
			g_iPlayerLevel[client] = 1;
			g_flPlayerXP[client] = 0.0;
			g_flPlayerNextLevelXP[client] = BASE_NEXT_LEVEL_XP;
			UpdatePlayerXP(client, highestXp);
			for (int i = 1; i <= itemsToGive; i++)
			{
				if (collectorItems < collectorLimit && GetRandomInt(1, 10) == 1)
				{
					GiveItem(client, GetRandomCollectorItem(class));
					collectorItems++;
				}
				else
				{
					GiveItem(client, GetRandomItem(79, 20, 1));
				}
			}
			
			if (g_iSaveDataEquipmentItem[invIndex] == Item_Null)
			{
				GiveItem(client, GetRandomItemEx(Quality_Strange));
			}
			
			// save now so it actually keeps our items
			SaveSurvivorInventory(client, invIndex);
			g_iSaveDataGivenItems[invIndex] += itemsToGive;
		}
		
		g_bSaveDataSlotClaimed[invIndex] = true;
		LoadSurvivorInventory(client, invIndex);
	}
	else // we should still update our items in case this is a respawn
	{
		UpdateItemsForPlayer(client, false);
	}
	
	CalculatePlayerMaxHealth(client, false, true);
	CalculatePlayerMaxSpeed(client);
	GiveCommunityItems(client);
	if (!IsFakeClient(client) && !GetCookieBool(client, g_coTutorialSurvivor))
	{
		CreateTimer(1.0, Timer_SurvivorTutorial, GetClientUserId(client), TIMER_FLAG_NO_MAPCHANGE);
	}
	
	CreateTimer(0.5, Timer_CheckCollectorItems, GetClientUserId(client), TIMER_FLAG_NO_MAPCHANGE);
}

public void Timer_CheckCollectorItems(Handle timer, int client)
{
	if (!(client = GetClientOfUserId(client)) || TF2_GetPlayerClass(client) == TFClass_Unknown)
	{
		return;
	}
	
	for (int i = 1; i < GetTotalItems(); i++)
	{
		if (GetItemQuality(i) == Quality_Collectors && PlayerHasItem(client, i, true, true) 
			&& GetCollectorItemClass(i) != TF2_GetPlayerClass(client))
		{
			PrintCenterText(client, "%t", "BadCollectorItems");
			break;
		}
	}
}

void UpdateItemsForPlayer(int client, bool updateStats=true)
{
	for (int i = 1; i < GetTotalItems(); i++)
	{
		UpdatePlayerItem(client, i, updateStats);
	}
}

void SetClassAttributes(int client)
{
	TFClassType class = TF2_GetPlayerClass(client);
	if (g_szSurvivorAttributes[class][0])
	{
		char buffer[MAX_ATTRIBUTE_STRING_LENGTH];
		strcopy(buffer, sizeof(buffer), g_szSurvivorAttributes[class]);
		ReplaceString(buffer, sizeof(buffer), " ; ", " = ");
		char attrs[32][32];
		int count = ExplodeString(buffer, " = ", attrs, 32, 32, true);
		
		int attrib, totalAttribs;
		float val;
		for (int n = 0; n <= count+1; n+=2)
		{
			attrib = StringToInt(attrs[n]);
			if (IsAttributeBlacklisted(attrib) || attrib <= 0)
				continue;
			
			val = StringToFloat(attrs[n+1]);
			totalAttribs++;
			if (totalAttribs >= MAX_ATTRIBUTES)
				break;
				
			TF2Attrib_SetByDefIndex(client, attrib, val);
		}
		
		if (totalAttribs > MAX_ATTRIBUTES)
		{
			char tfClassName[16];
			TF2_GetClassString(class, tfClassName, sizeof(tfClassName));
			LogError("[SetClassAttributes] Survivor class %i (%s) exceeded attribute limit of %i", view_as<int>(class), tfClassName, MAX_ATTRIBUTES);
		}
	}
}

bool IsQueueCandidate(int client)
{
	return IsClientInGame(client) && !IsFakeClient(client) && !IsSpecBot(client)
		&& TF2_GetClientTeam(client) != TFTeam_Spectator && !IsPlayerAFK(client)
		&& (!AreClientCookiesCached(client) || GetCookieBool(client, g_coBecomeSurvivor));
}

// Queue points as they will be at the next pick (non-Survivors get +10 at round end)
int GetProjectedSurvivorPoints(int client)
{
	return RF2_GetSurvivorPoints(client) + (IsPlayerSurvivor(client, false) ? 0 : 10);
}

void GetQueueStanding(int client, int &ahead, int &tied)
{
	ahead = 0;
	tied = 0;
	int points = GetProjectedSurvivorPoints(client);
	for (int i = 1; i <= MaxClients; i++)
	{
		if (i == client || !IsQueueCandidate(i))
			continue;
		
		int other = GetProjectedSurvivorPoints(i);
		if (other > points)
			ahead++;
		else if (other == points)
			tied++;
	}
}

void FormatQueueHud(int client, char[] buffer, int size, int &r, int &g, int &b)
{
	if (IsPlayerMinion(client))
	{
		Format(buffer, size, "%T", g_iPlayerSurvivorIndex[client] >= 0 ? "MinionHud" : "MinionHudLate", client, buffer);
	}
	
	int points = RF2_GetSurvivorPoints(client);
	if (!IsQueueCandidate(client))
	{
		Format(buffer, size, "%T", "QueueHudOptOut", client, buffer);
		return;
	}
	
	int ahead, tied, max = g_cvMaxSurvivors.IntValue;
	GetQueueStanding(client, ahead, tied);
	if (ahead + tied < max)
	{
		Format(buffer, size, "%T", IsPlayerMinion(client) ? "MinionHudNext" : "QueueHudNext", client, buffer, points);
		r = 100;
		b = 100;
	}
	else if (ahead < max)
	{
		Format(buffer, size, "%T", "QueueHudMaybe", client, buffer, points);
		b = 100;
	}
	else
	{
		Format(buffer, size, "%T", "QueueHudWait", client, buffer, points, ahead+1, max);
	}
}

public int SortSurvivorListByPoints(int index1, int index2, ArrayList array, Handle hndl)
{
	int client1 = array.Get(index1);
	int client2 = array.Get(index2);
	
	// move bots, AFK people and those who don't want to be survivors to the end of the list
	bool survivor1 = !AreClientCookiesCached(client1) || GetCookieBool(client1, g_coBecomeSurvivor);
	bool survivor2 = !AreClientCookiesCached(client2) || GetCookieBool(client2, g_coBecomeSurvivor);
	if (!survivor1 && !survivor2)
	{
		return 0;
	}
	else if (!survivor1)
	{
		return 1;
	}
	else if (!survivor2)
	{
		return -1;
	}
	
	if (IsPlayerAFK(client1) && IsPlayerAFK(client2))
	{
		return 0;
	}
	else if (IsFakeClient(client1) || IsPlayerAFK(client1))
	{
		return 1;
	}
	else if (IsFakeClient(client2) || IsPlayerAFK(client2))
	{
		return -1;
	}
	
	int points1 = RF2_GetSurvivorPoints(client1);
	int points2 = RF2_GetSurvivorPoints(client2);
	if (points1 == points2)
	{
		return 0;
	}
	
	return points1 > points2 ? -1 : 1;
}

public void Timer_SurvivorTutorial(Handle timer, int client)
{
	if (!(client = GetClientOfUserId(client)))
		return;
	
	PrintKeyHintText(client, "%t", "SurvivorTutorial");
	CreateTimer(13.0, Timer_SurvivorTutorial2, GetClientUserId(client), TIMER_FLAG_NO_MAPCHANGE);
}

public void Timer_SurvivorTutorial2(Handle timer, int client)
{
	if (!(client = GetClientOfUserId(client)))
		return;
	
	PrintKeyHintText(client, "%t", "SurvivorTutorial2");
	CreateTimer(13.0, Timer_SurvivorTutorial3, GetClientUserId(client), TIMER_FLAG_NO_MAPCHANGE);
}

public void Timer_SurvivorTutorial3(Handle timer, int client)
{
	if (!(client = GetClientOfUserId(client)))
		return;
	
	SetClientCookie(client, g_coTutorialSurvivor, "1");
}

void LoadSurvivorInventory(int client, int index)
{
	g_iPlayerEquipmentItem[client] = g_iSaveDataEquipmentItem[index];
	g_iPlayerEquipmentItemCharges[client] = 1;
	if (GetPlayerEquipmentItem(client) != Item_Null && PlayerHasItem(client, Item_BatteryCanteens))
	{
		g_flPlayerEquipmentItemCooldown[client] = GetPlayerEquipmentItemCooldown(client);
		g_bPlayerEquipmentCooldownActive[client] = true;
		CreateTimer(0.1, Timer_EquipmentCooldown, GetClientUserId(client), TIMER_REPEAT|TIMER_FLAG_NO_MAPCHANGE);
	}
	
	for (int i = 1; i < GetTotalItems(); i++)
	{
		if (!IsEquipmentItem(i))
			g_iPlayerItem[client][i] = g_iSaveDataItem[index][i];
			
		UpdatePlayerItem(client, i);
	}
	
	float cashBonus = 1.0 + (2.0 * float(g_iLoopCount));
	SetPlayerCash(client, 100.0 * RF2_Object_Base.GetCostMultiplier() * cashBonus * g_flStartMoneyMultiplier);
	g_iPlayerLevel[client] = g_iSaveDataLevel[index];
	g_flPlayerXP[client] = g_flSaveDataXP[index];
	g_iPlayerItemsTaken[RF2_GetSurvivorIndex(client)] = 0;
	
	if (g_iPlayerLevel[client] > 1)
	{
		g_flPlayerNextLevelXP[client] = g_flSaveDataNextLevelXP[index];
	}
	else
	{
		g_flPlayerNextLevelXP[client] = g_cvSurvivorBaseXpRequirement.FloatValue;
	}
}

void SaveSurvivorInventory(int client, int index, bool saveSteamId=true)
{
	if (index < 0)
		return;
	
	int totalItems;
	for (int i = 1; i < GetTotalItems(); i++)
	{
		if (IsEquipmentItem(i))
			continue;

		totalItems += GetPlayerItemCount(client, i, true, true);
	}

	// If we have no items and are level 1, DO. NOT. SAVE. ANYTHING. Because we can end up accidentally wiping someone's inventory.
	if (g_iPlayerLevel[client] <= 1 && totalItems <= 0 && GetPlayerEquipmentItem(client) == Item_Null)
	{
		return;
	}

	for (int i = 1; i < GetTotalItems(); i++)
	{
		if (IsEquipmentItem(i))
			continue;
		
		g_iSaveDataItem[index][i] = GetPlayerItemCount(client, i, true, true);
	}
	
	g_iSaveDataLevel[index] = g_iPlayerLevel[client];
	g_flSaveDataXP[index] = g_flPlayerXP[client];
	g_flSaveDataNextLevelXP[index] = g_flPlayerNextLevelXP[client];
	g_iSaveDataEquipmentItem[index] = GetPlayerEquipmentItem(client);
	
	char steamId[MAX_AUTHID_LENGTH], name[MAX_NAME_LENGTH];
	if (saveSteamId)
	{
		if (GetClientAuthId(client, AuthId_Steam2, steamId, sizeof(steamId)))
		{
			g_hPlayerSteamIDToInventoryIndex.SetValue(steamId, index, false);
		}
		
		// In case SteamIDs are unavailable, we can fall back to player names
		GetClientName(client, name, sizeof(name));
		g_hPlayerNameToInventoryIndex.SetValue(name, index, false);
	}
}

float GetHighestSurvivorXP()
{
	float highest;
	for (int i = 0; i < g_cvMaxSurvivors.IntValue; i++)
	{
		if (g_flSaveDataTotalXP[i] <= 0.0)
			continue;
	
		if (highest <= 1 || g_flSaveDataTotalXP[i] > highest)
			highest = g_flSaveDataTotalXP[i];
	}
	
	return highest;
}

int GetTotalSurvivorItems(int index=-1)
{
	int total;
	if (index >= 0)
	{
		for (int i = 0; i < MAX_ITEMS; i++)
		{
			total += g_iSaveDataItem[index][i];
		}
		
		return total;
	}
	
	for (int i = 0; i < MAX_INVENTORIES; i++)
	{
		for (int j = 0; j < MAX_ITEMS; j++)
		{
			total += g_iSaveDataItem[i][j];
		}
	}
	
	return total;
}

int GetTotalClaimedInventories()
{
	int total;
	for (int i = 0; i < MAX_INVENTORIES; i++)
	{
		if (g_bSaveDataSlotClaimed[i])
			total++;
	}
	
	return total;
}

void CalculateSurvivorItemShare(bool recalculate=true)
{
	int survivorCount;
	
	// We want to remember how many objects were spawned at the beginning of the round. 
	// If recalculate is true, don't touch our object count.
	static int objectCount;
	if (!recalculate)
	{
		objectCount = 0;
	}
	
	int entity = INVALID_ENT;
	RF2_Object_Crate crate;
	while ((entity = FindEntityByClassname(entity, "*")) != INVALID_ENT)
	{
		if (!IsValidEntity2(entity))
			continue;

		if (entity > 0 && entity <= MaxClients && IsPlayerSurvivor(entity, false))
			survivorCount++;
		
		if (!recalculate)
		{
			crate = RF2_Object_Crate(entity);
			if (crate.IsValid() && !crate.IsBonus && crate.Type != Crate_Strange && crate.Type != Crate_Haunted)
			{
				objectCount++;
			}
		}
	}
	
	if (survivorCount == 0)
		return;
	
	int itemShare = objectCount / survivorCount;
	for (int i = 0; i < MAXPLAYERS; i++)
	{
		if (survivorCount == 1)
		{
			g_iPlayerItemLimit[i] = 99999;
			break;
		}
		else
		{
			g_iPlayerItemLimit[i] = itemShare;
		}	
	}
	
	for (int i = 1; i <= MaxClients; i++)
	{
		if (IsClientInGame(i) && IsPlayerSurvivor(i, false))
		{
			g_iPlayerItemLimit[RF2_GetSurvivorIndex(i)] += GetPlayerCrateBonus(i);
		}
	}
}

bool IsSurvivorIndexValid(int index)
{
	for (int i = 1; i < MaxClients; i++)
	{
		if (!IsClientInGame(i))
			continue;
		
		if (RF2_GetSurvivorIndex(i) == index)
			return true;
	}
	
	return false;
}

int GetFreeSurvivorIndex()
{
	int max = IsUnderworldAllSurvivors() ? MaxClients : g_cvMaxSurvivors.IntValue;
	for (int i = 0; i < max; i++)
	{
		if (!IsSurvivorIndexValid(i))
			return i;
	}

	return -1;
}

void UpdatePlayerXP(int client, float xpAmount=0.0, bool silent=false)
{
	if (IsSingleplayer(false))
	{
		// XP is increased in singleplayer
		xpAmount *= 1.75;
	}
	
	g_flPlayerXP[client] += xpAmount;
	if (g_flPlayerXP[client] >= g_flPlayerNextLevelXP[client])
	{
		PlayerLevelUp(client, silent);
		
		float xpRemaining = g_flPlayerXP[client] - g_flPlayerNextLevelXP[client];
		float oldNextXP = g_flPlayerNextLevelXP[client];
		g_flPlayerNextLevelXP[client] *= g_cvSurvivorXpRequirementScale.FloatValue;
		
		// If we can still level up, do this again
		if (xpRemaining >= g_flPlayerNextLevelXP[client])
		{
			g_flPlayerXP[client] -= oldNextXP;
			UpdatePlayerXP(client, _, silent);
		}
		else
		{
			if (xpRemaining < 0.0)
				xpRemaining = FloatAbs(xpRemaining);
				
			g_flPlayerXP[client] = xpRemaining;
		}
	}
	
	g_flSaveDataTotalXP[RF2_GetSurvivorIndex(client)] += xpAmount;
}

void PlayerLevelUp(int client, bool silent=false)
{
	int oldLevel = g_iPlayerLevel[client];
	g_iPlayerLevel[client]++;
	if (silent)
		return;
	
	CalculatePlayerMaxHealth(client);
	CalculatePlayerMiscStats(client);
	RF2_PrintToChat(client, "%t", "YouLevelUp", oldLevel, g_iPlayerLevel[client]);
}

// No enemies in the Underworld, so everyone can play; queue points are kept.
bool IsUnderworldAllSurvivors()
{
	return IsInUnderworld() && g_cvUnderworldAllSurvivors.BoolValue;
}

bool IsPlayerSurvivor(int client, bool aliveOnly=true)
{
	return RF2_GetSurvivorIndex(client) >= 0 && (!aliveOnly || IsPlayerAlive(client)) && GetClientTeam(client) == TEAM_SURVIVOR;
}

bool IsSingleplayer(bool fullCheck=true)
{
	if (g_iSurvivorCount > 1)
		return false;
	
	return !fullCheck || GetTotalHumans(false) <= 1;
}

// Returns true if a player timed out and we're waiting for them to rejoin.
// single=true means only return if there are no players on RED (likely singleplayer).
bool WaitingForPlayerRejoin(bool single=false)
{
	if (single)
	{
		return g_hCrashedPlayerSteamIDs.Size > 0 && GetPlayersOnTeam(TEAM_SURVIVOR, true) == 0;
	}
	else
	{
		return g_hCrashedPlayerSteamIDs.Size > 0;
	}	
}

bool IsPlayerMinion(int client)
{
	return g_bPlayerIsMinion[client];
}

void SpawnMinion(int client)
{
	g_bPlayerIsMinion[client] = true;
	g_bPlayerSpawningAsMinion[client] = false;
	float pos[3], center[3];
	int target = GetRandomPlayer(TEAM_SURVIVOR);
	if (IsValidClient(target))
	{
		GetEntPos(target, center);
	}
	else
	{
		GetWorldCenter(center);
	}
	
	if (!GetSpawnPoint(center, pos, 0.0, 10000.0, _, _, _, _, _, 30.0))
	{
		CopyVectors(center, pos);
	}
	TFClassType class = view_as<TFClassType>(GetEntProp(client, Prop_Send, "m_iDesiredPlayerClass"));
	if (class == TFClass_Unknown)
	{
		class = view_as<TFClassType>(GetRandomInt(1, 9));
	}
	
	TF2_SetPlayerClass(client, class);
	TF2_RespawnPlayer(client);
	TF2_RemoveAllWeapons(client);
	TF2_RemoveDemoShield(client);
	int entity = MaxClients+1;
	while ((entity = FindEntityByClassname(entity, "tf_powerup_bottle")) != INVALID_ENT)
	{
		if (GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity") == client)
		{
			TF2_RemoveWearable(client, entity);
			break;
		}
	}
	
	g_iPlayerVoiceType[client] = VoiceType_Robot;
	g_iPlayerVoicePitch[client] = SNDPITCH_HIGH;
	g_iPlayerFootstepType[client] = FootstepType_Robot;
	g_iPlayerBaseHealth[client] = g_iSurvivorMinionHealth[class];
	g_flPlayerMaxSpeed[client] = g_flSurvivorMinionSpeed[class];
	TeleportEntity(client, pos);
	for (int i = 0; i < g_iSurvivorMinionWeaponCount[class]; i++)
	{
		if (StrContains(g_szSurvivorMinionWeaponClass[class][i], "tf_wearable") == 0)
		{
			CreateWearable(client, g_szSurvivorMinionWeaponClass[class][i], 
				g_iSurvivorMinionWeaponIndex[class][i],
				g_szSurvivorMinionWeaponAttributes[class][i],
				g_bSurvivorMinionWeaponStaticAttrs[class][i]);
		}
		else
		{
			CreateWeapon(client, g_szSurvivorMinionWeaponClass[class][i], 
				g_iSurvivorMinionWeaponIndex[class][i],
				g_szSurvivorMinionWeaponAttributes[class][i],
				g_bSurvivorMinionWeaponStaticAttrs[class][i]);
		}
	}

	switch (class)
	{
		case TFClass_Scout: SetVariantString(MODEL_BOT_SCOUT);
		case TFClass_Soldier: SetVariantString(MODEL_BOT_SOLDIER);
		case TFClass_Pyro: SetVariantString(MODEL_BOT_PYRO);
		case TFClass_DemoMan: SetVariantString(MODEL_BOT_DEMO);
		case TFClass_Heavy: SetVariantString(MODEL_BOT_HEAVY);
		case TFClass_Engineer: SetVariantString(MODEL_BOT_ENGINEER);
		case TFClass_Medic: SetVariantString(MODEL_BOT_MEDIC);
		case TFClass_Sniper: SetVariantString(MODEL_BOT_SNIPER);
		case TFClass_Spy: SetVariantString(MODEL_BOT_SPY);
	}
	
	AcceptEntityInput(client, "SetCustomModel");
	SetEntProp(client, Prop_Send, "m_bUseClassAnimations", true);
	SetEntPropFloat(client, Prop_Send, "m_flModelScale", 0.5);
	TF2_AddCondition(client, TFCond_UberchargedCanteen, 2.5);
	TF2Attrib_SetByName(client, "dmg taken from crit reduced", 0.25);
	TF2Attrib_SetByName(client, "damage force reduction", 0.25);
	CBaseEntity(client).AddFlag(FL_NOTARGET);
	if (g_iLoopCount >= 1)
	{
		TF2_AddCondition(client, TFCond_DefenseBuffed);
		TF2_AddCondition(client, TFCond_Buffed);
		TF2_AddCondition(client, TFCond_RuneHaste);
		TF2_AddCondition(client, TFCond_SpeedBuffAlly);
		TF2Attrib_SetByName(client, "increased jump height", 2.0);
		TF2Attrib_SetByName(client, "increased air control", 2.0);
		TF2Attrib_SetByName(client, "dmg from melee increased", 0.5);
	}
}

// Each benched human earns 1/SurvivorCount of a crate roll per Survivor pickup.
void ShareItemWithBench()
{
	if (!g_cvBenchItemShare.BoolValue || g_iSurvivorCount <= 0 || !g_hPlayerSteamIDToInventoryIndex)
		return;
	
	for (int i = 1; i <= MaxClients; i++)
	{
		int invIndex = GetBenchInventoryIndex(i);
		if (invIndex < 0)
			continue;
		
		g_flSaveDataBenchCredit[invIndex] += 1.0 / float(g_iSurvivorCount);
		if (g_flSaveDataBenchCredit[invIndex] < 1.0)
			continue;
		
		g_flSaveDataBenchCredit[invIndex] -= 1.0;
		GiveBenchItem(i, invIndex, RollBenchCrateItem(i, invIndex));
	}
}

// At stage end, half an item or more of bench credit rounds up to a full item
void RoundUpBenchCredit()
{
	for (int i = 1; i <= MaxClients; i++)
	{
		int invIndex = GetBenchInventoryIndex(i);
		if (invIndex < 0 || g_flSaveDataBenchCredit[invIndex] < 0.5)
			continue;
		
		g_flSaveDataBenchCredit[invIndex] = 0.0;
		GiveBenchItem(i, invIndex, RollBenchCrateItem(i, invIndex));
	}
}

// Saved inventory of a benched BLU human, or -1
int GetBenchInventoryIndex(int client)
{
	if (!g_cvBenchItemShare.BoolValue || !g_hPlayerSteamIDToInventoryIndex
		|| !IsClientInGame(client) || IsFakeClient(client) || GetClientTeam(client) != TEAM_ENEMY)
		return -1;
	
	char steamId[MAX_AUTHID_LENGTH];
	int invIndex = -1;
	if (!GetClientAuthId(client, AuthId_Steam2, steamId, sizeof(steamId))
		|| !g_hPlayerSteamIDToInventoryIndex.GetValue(steamId, invIndex))
		return -1;
	
	return invIndex;
}

void GiveBenchItem(int client, int invIndex, int item)
{
	if (item <= Item_Null)
		return;
	
	if (IsEquipmentItem(item))
		g_iSaveDataEquipmentItem[invIndex] = item;
	else
		g_iSaveDataItem[invIndex][item]++;
	
	char itemName[128], qualityTag[32];
	GetItemName(item, itemName, sizeof(itemName));
	GetQualityColorTag(GetItemQuality(item), qualityTag, sizeof(qualityTag));
	RF2_PrintToChat(client, "%t", "BenchItemShare", qualityTag, itemName);
	LogMessage("[Queue] Bench share: %L got %s", client, itemName);
}

// Gives each benched player their own Teleporter event reward
void GiveBenchTeleporterRewards()
{
	for (int i = 1; i <= MaxClients; i++)
	{
		int invIndex = GetBenchInventoryIndex(i);
		if (invIndex < 0)
			continue;
		
		GiveBenchItem(i, invIndex, GetRandomInt(1, 10) <= 2
			? GetRandomCollectorItem(GetBenchCollectorClass(i, invIndex))
			: GetRandomItemEx(Quality_Genuine));
	}
}

// 1 in Survivor count chance that a random benched player gets an Unusual too
void ShareUnusualWithBench()
{
	if (g_iSurvivorCount <= 0 || GetRandomInt(1, g_iSurvivorCount) != 1)
		return;
	
	int clients[MAXPLAYERS], count;
	for (int i = 1; i <= MaxClients; i++)
	{
		if (GetBenchInventoryIndex(i) >= 0)
			clients[count++] = i;
	}
	
	if (count == 0)
		return;
	
	int client = clients[GetRandomInt(0, count-1)];
	GiveBenchItem(client, GetBenchInventoryIndex(client), GetRandomItemEx(Quality_Unusual));
}

// Benched Pillar of Hats owners earn each kill's metal chance split across Survivors
void ShareBenchPillarOfHats()
{
	if (g_iSurvivorCount <= 0)
		return;
	
	static const int metals[3] = {Item_ScrapMetal, Item_ReclaimedMetal, Item_RefinedMetal};
	for (int i = 1; i <= MaxClients; i++)
	{
		int invIndex = GetBenchInventoryIndex(i);
		if (invIndex < 0)
			continue;
		
		int count = g_iSaveDataItem[invIndex][Item_PillarOfHats];
		if (count <= 0)
			continue;
		
		if (g_iSaveDataMetalStage[invIndex] != g_iStagesCompleted)
		{
			g_iSaveDataMetalStage[invIndex] = g_iStagesCompleted;
			g_iSaveDataMetalDropped[invIndex] = 0;
		}
		
		int limit = RoundToFloor(GetItemMod(Item_PillarOfHats, 3) + GetItemMod(Item_PillarOfHats, 4) * float(count-1));
		for (int m = 0; m < 3 && g_iSaveDataMetalDropped[invIndex] < limit; m++)
		{
			g_flSaveDataMetalCredit[invIndex][m] += GetItemMod(Item_PillarOfHats, m) * float(count) / float(g_iSurvivorCount);
			if (g_flSaveDataMetalCredit[invIndex][m] < 1.0)
				continue;
			
			g_flSaveDataMetalCredit[invIndex][m] -= 1.0;
			g_iSaveDataMetalDropped[invIndex]++;
			GiveBenchItem(i, invIndex, metals[m]);
		}
	}
}

void GiveBenchItemToAll(int item)
{
	for (int i = 1; i <= MaxClients; i++)
	{
		int invIndex = GetBenchInventoryIndex(i);
		if (invIndex >= 0)
			GiveBenchItem(i, invIndex, item);
	}
}

// Forfeit recipient: -2 none, -1 Survivor, else benched player's inventory
int GetForfeitRecipient(int client, int forfeiter, int forfeiterInv)
{
	if (client == forfeiter || !IsClientInGame(client))
		return -2;
	
	if (IsPlayerSurvivor(client, false))
		return -1;
	
	int invIndex = GetBenchInventoryIndex(client);
	return invIndex >= 0 && invIndex != forfeiterInv ? invIndex : -2;
}

int GetForfeitRecipientQualityCount(int client, int recipient, int quality)
{
	if (recipient < 0)
		return GetPlayerItemsOfQuality(client, quality);
	
	int total;
	for (int i = 1; i < GetTotalItems(); i++)
	{
		if (GetItemQuality(i) == quality)
			total += g_iSaveDataItem[recipient][i];
	}
	
	return total;
}

int GetForfeitCollectorItem(int client)
{
	int invIndex = GetBenchInventoryIndex(client);
	return GetRandomCollectorItem(invIndex >= 0 ? GetBenchCollectorClass(client, invIndex) : TF2_GetPlayerClass(client));
}

bool ForfeitRecipientHasEquipment(int client)
{
	int invIndex = GetBenchInventoryIndex(client);
	return invIndex >= 0 ? g_iSaveDataEquipmentItem[invIndex] != Item_Null : GetPlayerEquipmentItem(client) != Item_Null;
}

void GiveForfeitItem(int client, int item)
{
	int invIndex = GetBenchInventoryIndex(client);
	if (invIndex < 0)
	{
		GiveItem(client, item);
	}
	else if (IsEquipmentItem(item))
	{
		g_iSaveDataEquipmentItem[invIndex] = item;
	}
	else
	{
		g_iSaveDataItem[invIndex][item]++;
	}
}

// Rolls a naturally spawning crate type, then that crate's item.
static int RollBenchCrateItem(int client, int invIndex)
{
	bool hasEquipment = g_iSaveDataEquipmentItem[invIndex] != Item_Null;
	int totalWeight;
	for (int type = 0; type < CrateType_Max; type++)
	{
		totalWeight += GetBenchCrateWeight(type, hasEquipment);
	}
	
	if (totalWeight <= 0)
		return Item_Null;
	
	int crateType, roll = GetRandomInt(1, totalWeight);
	for (crateType = 0; crateType < CrateType_Max; crateType++)
	{
		roll -= GetBenchCrateWeight(crateType, hasEquipment);
		if (roll <= 0)
			break;
	}
	
	int item;
	switch (crateType)
	{
		case Crate_Normal: item = GetRandomItem(79, 20, 1);
		case Crate_Large: item = GetRandomItem(_, 85, 15);
		case Crate_Strange: item = GetRandomItemEx(Quality_Strange);
		case Crate_Collectors: item = GetRandomCollectorItem(GetBenchCollectorClass(client, invIndex));
		case Crate_Multi:
		{
			int quality;
			do
			{
				quality = GetRandomMultiCrateQuality();
			}
			while (quality == Quality_Strange && hasEquipment);
			
			item = quality == Quality_Collectors
				? GetRandomCollectorItem(GetBenchCollectorClass(client, invIndex))
				: GetRandomItemEx(quality);
		}
	}
	
	if (IsEquipmentItem(item) && hasEquipment)
		return Item_Null;
	
	return item;
}

// No Haunted crates, and no Strange crates while the Strange slot is taken.
static int GetBenchCrateWeight(int type, bool hasEquipment)
{
	if (type == Crate_Haunted || type == Crate_Strange && hasEquipment)
		return 0;
	
	return GetCrateSpawnWeight(type);
}

// Class with the most Collector's items in the saved inventory, else the current class.
TFClassType GetBenchCollectorClass(int client, int invIndex)
{
	int counts[TF_CLASSES];
	for (int i = 1; i < GetTotalItems(); i++)
	{
		if (GetItemQuality(i) == Quality_Collectors && g_iSaveDataItem[invIndex][i] > 0)
			counts[view_as<int>(GetCollectorItemClass(i))] += g_iSaveDataItem[invIndex][i];
	}
	
	TFClassType best = TF2_GetPlayerClass(client);
	for (int c = 1; c < TF_CLASSES; c++)
	{
		if (counts[c] > counts[view_as<int>(best)])
			best = view_as<TFClassType>(c);
	}
	
	if (best == TFClass_Unknown)
		best = view_as<TFClassType>(GetRandomInt(1, 9));
	
	return best;
}

// Inventory slot saved for this player, -1 if none
int FindSavedInventoryIndex(int client)
{
	int index = -1;
	char steamId[MAX_AUTHID_LENGTH], name[MAX_NAME_LENGTH];
	GetClientName(client, name, sizeof(name));
	if (GetClientAuthId(client, AuthId_Steam2, steamId, sizeof(steamId)))
	{
		if (g_hPlayerSteamIDToInventoryIndex && !g_hPlayerSteamIDToInventoryIndex.GetValue(steamId, index))
		{
			g_hPlayerNameToInventoryIndex.GetValue(name, index);
		}
	}
	else if (g_hPlayerNameToInventoryIndex)
	{
		g_hPlayerNameToInventoryIndex.GetValue(name, index);
	}
	
	return index;
}

int PickInventoryIndex(int client)
{
	int index = FindSavedInventoryIndex(client);
	if (index == -1) // we don't have an inventory, pick an empty one
	{
		for (int i = 0; i < MAX_INVENTORIES; i++)
		{
			if (!g_bSaveDataSlotClaimed[i])
				return i;
		}
	}
	
	return index;
}

// Returns total number of items the player is lagging behind by, 0 otherwise.
// Compares the total items of this player to whoever has the most items.
int GetPlayerCrateBonus(int client)
{
	if (g_iLoopCount > 0)
		return 0;
	
	float lagBehindPercent = g_cvSurvivorLagBehindThreshold.FloatValue;
	if (lagBehindPercent <= 0.0)
		return 0;
	
	int count;
	int highestItems, itemHogger;
	for (int i = 1; i <= MaxClients; i++)
	{
		if (!IsClientInGame(i) || !IsPlayerSurvivor(i))
			continue;
		
		count = GetTotalSurvivorItems(g_iPlayerInventoryIndex[i]);
		if (highestItems == 0 || count > highestItems)
		{
			highestItems = count;
			itemHogger = i;
		}
	}
	
	if (highestItems <= 0 || itemHogger == client)
		return 0;
	
	int myCount = GetTotalSurvivorItems(g_iPlayerInventoryIndex[client]);
	if (RoundToFloor(float(highestItems) * lagBehindPercent) >= myCount)
	{
		return imin(highestItems-myCount, g_cvSurvivorMaxExtraCrates.IntValue);
	}
	
	return 0;
}

// live check means we are checking this during gameplay, not during initialization or when round is starting etc.
bool IsItemSharingEnabled(bool liveCheck=true)
{
	if (g_bDisableItemSharing || !g_cvItemShareEnabled.BoolValue)
		return false;
	
	if (GetRF2GameRules().DisableItemSharing)
		return false;
	
	// count bots for debugging purposes
	if (IsSingleplayer(false) || GetPlayersOnTeam(TEAM_SURVIVOR, true, false) <= 1)
		return false;
	
	int loopCount = g_cvItemShareDisableLoopCount.IntValue;
	if (loopCount > 0 && g_iLoopCount >= loopCount && g_cvItemShareEnabled.IntValue == 1)
		return false;
	
	if (IsInUnderworld())
		return false;
	
	// anything below this will only be checked during gameplay
	if (!liveCheck)
		return true;
	
	if (g_bItemSharingDisabledForMap)
		return false;
	
	bool playersNeedItems;
	if (g_cvItemShareEnabled.IntValue == 1 && g_cvItemShareDisableThreshold.FloatValue > 0.0 && !IsSingleplayer(false))
	{
		for (int i = 1; i <= MaxClients; i++)
		{
			if (IsClientInGame(i) && IsPlayerSurvivor(i) && !DoesPlayerHaveEnoughItems(i))
			{
				playersNeedItems = true;
				break;
			}
		}
	}
	
	if (IsStageCleared() && g_cvItemShareEnabled.IntValue == 1 && !playersNeedItems)
		return false;
	
	return playersNeedItems;
}

bool DoesPlayerHaveEnoughItems(int client)
{
	if (GetCookieInt(client, g_coItemShareKarma) <= -2) // bad karma, don't take this player into consideration
		return true;
	
	if (g_bPlayerItemShareExcluded[client])
		return true;
	
	// player is taking too long to pick stuff up
	if (!IsBossEventActive() || g_iTanksKilledObjective >= g_iTankKillRequirement)
	{
		if (g_flPlayerTimeSinceLastItemPickup[client]+g_cvItemShareMaxTime.FloatValue < GetTickedTime())
		{
			g_bPlayerItemShareExcluded[client] = true;
			return true;
		}
	}
	
	if (g_cvItemShareDisableThreshold.FloatValue <= 0.0 || g_iPlayerItemsTaken[RF2_GetSurvivorIndex(client)] >= GetPlayerRequiredItems(client))
		return true;
	
	// don't bother with AFK players
	if (IsPlayerAFK(client))
		return true;
	
	if (IsStageCleared())
	{
		// players who don't have enough money to purchase a small crate at the end of the stage also don't count
		if (GetPlayerCash(client) < g_cvObjectBaseCost.FloatValue * g_flCurrentCostMult)
		{
			return true;
		}
	}
	
	return false;
}

int GetPlayerRequiredItems(int client)
{
	return RoundFloat(float(g_iPlayerItemLimit[RF2_GetSurvivorIndex(client)]) * g_cvItemShareDisableThreshold.FloatValue);
}

bool AreAnyPlayersLackingItems()
{
	if (!IsItemSharingEnabled())
		return false;
	
	for (int i = 1; i <= MaxClients; i++)
	{
		if (IsClientInGame(i) && IsPlayerSurvivor(i) && !DoesPlayerHaveEnoughItems(i))
		{
			return true;
		}
	}

	return false;
}

// Returns all alive survivors who are not minions
int GetAliveSurvivors()
{
	int count;
	for (int i = 1; i <= MaxClients; i++)
	{
		if (!IsClientInGame(i))
			continue;
		
		if (IsPlayerSurvivor(i) && !IsPlayerMinion(i))
		{
			count++;
		}
	}
	
	return count;
}

void GiveCommunityItems(int client)
{
	if (!PlayerHasItem(client, ItemCommunity_MercMedal) && (GetCookieBool(client, g_coEarnedAllAchievements) || PlayerHasAllAchievements(client)))
	{
		GiveItem(client, ItemCommunity_MercMedal);
	}
}

void RunAbsenceCheck()
{
	StringMapSnapshot snapshot = g_hPlayerSteamIDToInventoryIndex.Snapshot();
	char steamId[128];
	for (int i = 0; i < snapshot.Length; i++)
	{
		int invIndex;
		snapshot.GetKey(i, steamId, sizeof(steamId));
		if (g_hPlayerSteamIDToInventoryIndex.GetValue(steamId, invIndex)
			&& FindPlayerBySteamID(steamId, AuthId_Steam2) == INVALID_ENT
			&& IsInventoryAllowedToForfeit(invIndex))
		{
			// Penalize this player for their absence.
			// If they're absent enough times, or if we are in the final area, forfeit their inventory
			// so that their items do not go to waste.
			if (g_iSaveDataAbsenceCount[invIndex] == g_cvPlayerAbsenceLimit.IntValue || IsInFinalMap())
			{
				ForfeitItemsByInvIndex(invIndex);
			}
			
			g_iSaveDataAbsenceCount[invIndex]++;
		}
		else
		{
			g_iSaveDataAbsenceCount[invIndex] = 0;
		}
	}

	delete snapshot;
}

void ForfeitItems(int client)
{
	bool hasRecipient;
	for (int c = 1; c <= MaxClients; c++)
	{
		if (GetForfeitRecipient(c, client, g_iPlayerInventoryIndex[client]) != -2)
		{
			hasRecipient = true;
			break;
		}
	}
	
	if (!hasRecipient)
	{
		RF2_PrintToChat(client, "%t", "ForfeitNoRecipients");
		return;
	}
	
	int itemCounts[MAXPLAYERS][Quality_MaxValid];
	ArrayList players = new ArrayList();
	for (int i = 1; i < Quality_MaxValid; i++)
	{
		if (i == Quality_Community)
			continue;

		// Compile all items into a big list
		ArrayList itemPool = new ArrayList();
		for (int item = 1; item < GetTotalItems(); item++)
		{
			int count = GetPlayerItemCount(client, item, true, true);
			if (GetItemQuality(item) == i && count > 0)
			{
				while (count > 0)
				{
					itemPool.Push(item);
					itemPool.SwapAt(GetRandomInt(0, itemPool.Length-1), GetRandomInt(0, itemPool.Length-1));
					count--;
				}

				if (i == Quality_Strange || i == Quality_HauntedStrange)
				{
					break; // we can stop at this point since we can only have one of these anyways
				}
			}
		}
		
		// Distribute items starting with the player who has the least total of this quality
		while (itemPool.Length > 0)
		{
			int poorestPlayer = INVALID_ENT;
			int lowestCount = -1;
			for (int c = 1; c <= MaxClients; c++)
			{
				int recipient = GetForfeitRecipient(c, client, g_iPlayerInventoryIndex[client]);
				if (recipient == -2)
					continue;
				
				players.Push(c);
				players.SwapAt(GetRandomInt(0, players.Length-1), GetRandomInt(0, players.Length-1));
				int count = GetForfeitRecipientQualityCount(c, recipient, i);
				if (poorestPlayer == INVALID_ENT || count < lowestCount)
				{
					poorestPlayer = c;
					lowestCount = count;
				}
			}

			if (poorestPlayer != INVALID_ENT)
			{
				int chosenItem;
				if (i == Quality_Collectors)
				{
					chosenItem = GetForfeitCollectorItem(poorestPlayer);
				}
				else if (i == Quality_Haunted || i == Quality_HauntedStrange)
				{
					// haunted items get converted back into keys
					chosenItem = Item_HauntedKey;
				}
				else
				{
					chosenItem = itemPool.Get(0);
				}
				
				itemPool.Erase(0);
				GiveForfeitItem(poorestPlayer, chosenItem);
				itemCounts[poorestPlayer][i]++;
			}
			else
			{
				break;
			}
		}
		
		delete itemPool;
	}
	
	for (int i = 1; i <= MaxClients; i++)
	{
		if (client == i || !IsClientInGame(i))
			continue;

		for (int q = 1; q < Quality_MaxValid; q++)
		{
			if (itemCounts[i][q] > 0)
			{
				char colorTag[32], qualityName[32];
				GetQualityColorTag(q, colorTag, sizeof(colorTag));
				GetQualityName(q, qualityName, sizeof(qualityName), i);
				RF2_PrintToChat(i, "%t", "ForfeitReceive", 
					itemCounts[i][q], colorTag, qualityName, client);
			}
		}
	}
	
	// If we have a strange item, give it to a random player who does not have one
	int equipment = GetPlayerEquipmentItem(client);
	if (equipment != Item_Null)
	{
		while (players.Length > 0)
		{
			int randomPlayer = players.Get(GetRandomInt(0, players.Length-1));
			players.Erase(players.FindValue(randomPlayer));
			if (!ForfeitRecipientHasEquipment(randomPlayer))
			{
				GiveForfeitItem(randomPlayer, equipment);
				break;
			}
		}
	}
	
	delete players;
	g_iPlayerEquipmentItem[client] = Item_Null;
	SetAllInArray(g_iPlayerItem[client], sizeof(g_iPlayerItem[]), 0);
	UpdateItemsForPlayer(client);
	PrintCenterTextAll("%t", "PlayerForfeited", client);
}

void ForfeitItemsByInvIndex(int index)
{
	int itemCounts[MAXPLAYERS][Quality_MaxValid];
	ArrayList players = new ArrayList();
	for (int i = 1; i < Quality_MaxValid; i++)
	{
		if (i == Quality_Community)
			continue;

		// Compile all items into a big list
		ArrayList itemPool = new ArrayList();
		for (int item = 1; item < GetTotalItems(); item++)
		{
			int count = g_iSaveDataItem[index][item];
			if (GetItemQuality(item) == i && count > 0)
			{
				while (count > 0)
				{
					itemPool.Push(item);
					itemPool.SwapAt(GetRandomInt(0, itemPool.Length-1), GetRandomInt(0, itemPool.Length-1));
					count--;
				}

				if (i == Quality_Strange || i == Quality_HauntedStrange)
				{
					break; // we can stop at this point since we can only have one of these anyways
				}
			}
		}
		
		// Distribute items starting with the player who has the least total of this quality
		while (itemPool.Length > 0)
		{
			int poorestPlayer = INVALID_ENT;
			int lowestCount = -1;
			for (int c = 1; c <= MaxClients; c++)
			{
				int recipient = GetForfeitRecipient(c, INVALID_ENT, index);
				if (recipient == -2)
					continue;
				
				players.Push(c);
				players.SwapAt(GetRandomInt(0, players.Length-1), GetRandomInt(0, players.Length-1));
				int count = GetForfeitRecipientQualityCount(c, recipient, i);
				if (poorestPlayer == INVALID_ENT || count < lowestCount)
				{
					poorestPlayer = c;
					lowestCount = count;
				}
			}

			if (poorestPlayer != INVALID_ENT)
			{
				int chosenItem;
				if (i == Quality_Collectors)
				{
					chosenItem = GetForfeitCollectorItem(poorestPlayer);
				}
				else if (i == Quality_Haunted || i == Quality_HauntedStrange)
				{
					// haunted items get converted back into keys
					chosenItem = Item_HauntedKey;
				}
				else
				{
					chosenItem = itemPool.Get(0);
				}
				
				itemPool.Erase(0);
				GiveForfeitItem(poorestPlayer, chosenItem);
				itemCounts[poorestPlayer][i]++;
			}
			else
			{
				break;
			}
		}
		
		delete itemPool;
	}
	
	StringMapSnapshot snapshot = g_hPlayerNameToInventoryIndex.Snapshot();
	char name[64];
	name = "[unknown player]";
	int nameIndex;
	for (int i = 0; i < snapshot.Length; i++)
	{
		snapshot.GetKey(i, name, sizeof(name));
		if (g_hPlayerNameToInventoryIndex.GetValue(name, nameIndex) && index == nameIndex)
		{
			break;
		}
	}
	
	delete snapshot;
	for (int i = 1; i <= MaxClients; i++)
	{
		if (!IsClientInGame(i))
			continue;
		
		for (int q = 1; q < Quality_MaxValid; q++)
		{
			if (itemCounts[i][q] > 0)
			{
				char colorTag[32], qualityName[32];
				GetQualityColorTag(q, colorTag, sizeof(colorTag));
				GetQualityName(q, qualityName, sizeof(qualityName), i);
				RF2_PrintToChat(i, "%t", "ForfeitReceive2", 
					itemCounts[i][q], colorTag, qualityName, name);
			}
		}
	}
	
	// If we have a strange item, give it to a random player who does not have one
	int equipment = g_iSaveDataEquipmentItem[index];
	if (equipment != Item_Null)
	{
		while (players.Length > 0)
		{
			int randomPlayer = players.Get(GetRandomInt(0, players.Length-1));
			players.Erase(players.FindValue(randomPlayer));
			if (!ForfeitRecipientHasEquipment(randomPlayer))
			{
				GiveForfeitItem(randomPlayer, equipment);
				break;
			}
		}
	}
	
	delete players;
	g_iSaveDataEquipmentItem[index] = Item_Null;
	SetAllInArray(g_iSaveDataItem[index], sizeof(g_iSaveDataItem[]), 0);
	RF2_PrintToChatAll("%t", "PlayerForfeited2", name);
	PrintCenterTextAll("%t", "PlayerForfeited2", name);
}

bool IsInventoryAllowedToForfeit(int invIndex)
{
	if (g_bSaveDataSlotPresentAtStart[invIndex])
		return true;
	
	return g_iSaveDataCompletedStages[invIndex] >= g_cvMinStagesClearedToForfeit.IntValue;
}

bool IsAtItemShareLimit(int client)
{
	int survivorIndex = g_iPlayerSurvivorIndex[client];
	if (survivorIndex == -1)
		return false;
		
	return g_iPlayerItemLimit[survivorIndex] > 0
		&& g_iPlayerItemsTaken[survivorIndex] >= g_iPlayerItemLimit[survivorIndex]
		&& IsItemSharingEnabled();
}