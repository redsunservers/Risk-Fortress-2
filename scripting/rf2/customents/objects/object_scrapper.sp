#pragma semicolon 1
#pragma newdecls required

#define MODEL_SCRAPPER "models/props_trainyard/blast_furnace_skybox002.mdl"
static CEntityFactory g_Factory;
static bool g_bAutoScrapSavedMenu[MAXPLAYERS];

methodmap RF2_Object_Scrapper < RF2_Object_Base
{
	public RF2_Object_Scrapper(int entity)
	{
		return view_as<RF2_Object_Scrapper>(entity);
	}
	
	public static CEntityFactory GetFactory()
	{
		return g_Factory;
	}
	
	public bool IsValid()
	{
		if (!IsValidEntity2(this.index))
		{
			return false;
		}
		
		return CEntityFactory.GetFactoryOfEntity(this.index) == g_Factory;
	}
	
	public static void Init()
	{
		g_Factory = new CEntityFactory("rf2_object_scrapper", OnCreate);
		g_Factory.DeriveFromFactory(RF2_Object_Base.GetFactory());
		g_Factory.Install();
		HookMapStart(Scrapper_OnMapStart);
	}
	
	public static void ShowScrapMenu(int client, bool message=true)
	{
		if (message)
			RunAutoScrapper(client, false);
		Menu menu = new Menu(Menu_ItemScrapper);
		menu.SetTitle("%T", "ScrapTitle", client);
		int item;
		char info[8], display[128], itemName[64], qualityName[32];
		bool collector;
		TFClassType class = TF2_GetPlayerClass(client);
		ArrayList itemList = GetSortedItemList(true, false);
		for (int i = 0; i < itemList.Length; i++)
		{
			item = itemList.Get(i);
			if (!PlayerHasItem(client, item, true) || GetItemQuality(item) == Quality_Community || GetItemQuality(item) == Quality_Strange)
				continue;	
			
			if (g_iPlayerCollectorSwapCount[client] < 2 && !collector 
				&& GetItemQuality(item) == Quality_Collectors && GetCollectorItemClass(item) != class)
			{
				FormatEx(display, sizeof(display), "%T", "ScrapCollectors", client);
				menu.InsertItem(0, "scrap_collectors", display);
				collector = true;
			}
			
			IntToString(item, info, sizeof(info));
			GetItemName(item, itemName, sizeof(itemName), false, client);
			GetQualityName(GetItemQuality(item), qualityName, sizeof(qualityName), client);
			if (IsEquipmentItem(item))
			{
				FormatEx(display, sizeof(display), "%s (%s)", itemName, qualityName);
			}
			else
			{
				FormatEx(display, sizeof(display), "%s[%i] (%s)", itemName, GetPlayerItemCount(client, item, true), qualityName);
			}
			
			menu.AddItem(info, display);
		}

		delete itemList;
		AddAutoScrapperMenuItem(menu, client);
		menu.DisplayAt(client, imin(g_iPlayerLastScrapMenuItem[client], menu.ItemCount - 1), 12);
	}
	
	// Pre-round: scraps the player's saved inventory directly
	public static void ShowSavedScrapMenu(int client, bool message=true)
	{
		if (message)
			RunAutoScrapper(client, true);
		int index = FindSavedInventoryIndex(client);
		Menu menu = new Menu(Menu_SavedItemScrapper);
		menu.SetTitle("%T", "ScrapTitle", client);
		int item;
		char info[8], display[128], itemName[64], qualityName[32];
		ArrayList itemList = GetSortedItemList(true, false);
		for (int i = 0; index != -1 && i < itemList.Length; i++)
		{
			item = itemList.Get(i);
			if (!SavedInventoryHasItem(index, item) || GetItemQuality(item) == Quality_Community || GetItemQuality(item) == Quality_Strange)
				continue;
			
			IntToString(item, info, sizeof(info));
			GetItemName(item, itemName, sizeof(itemName), false, client);
			GetQualityName(GetItemQuality(item), qualityName, sizeof(qualityName), client);
			if (IsEquipmentItem(item))
			{
				FormatEx(display, sizeof(display), "%s (%s)", itemName, qualityName);
			}
			else
			{
				FormatEx(display, sizeof(display), "%s[%i] (%s)", itemName, g_iSaveDataItem[index][item], qualityName);
			}
			
			menu.AddItem(info, display);
		}
		
		delete itemList;
		AddAutoScrapperMenuItem(menu, client);
		menu.DisplayAt(client, imin(g_iPlayerLastScrapMenuItem[client], menu.ItemCount - 1), 12);
	}
}

static bool SavedInventoryHasItem(int index, int item)
{
	return IsEquipmentItem(item) ? g_iSaveDataEquipmentItem[index] == item : g_iSaveDataItem[index][item] > 0;
}

// Metal/keys received for scrapping one item; returns how many
static int GetScrapRewards(int item, int rewards[2])
{
	switch (GetItemQuality(item))
	{
		case Quality_Normal: rewards[0] = Item_ScrapMetal;
		case Quality_Genuine: rewards[0] = Item_ReclaimedMetal;
		case Quality_Unusual: rewards[0] = Item_RefinedMetal;
		case Quality_Collectors:
		{
			rewards[0] = Item_ScrapMetal;
			rewards[1] = Item_ReclaimedMetal;
			return 2;
		}
		default:
		{
			if (!IsHauntedItem(item))
				return 0;
			
			rewards[0] = Item_HauntedKey;
		}
	}
	
	return 1;
}

static void PrintScrapResult(int client, int item, const int rewards[2], int rewardCount)
{
	char itemName[64], reward1[64], reward2[64];
	GetItemName(item, itemName, sizeof(itemName), false, client);
	if (rewardCount == 2)
	{
		GetItemName(rewards[0], reward1, sizeof(reward1), false, client);
		GetItemName(rewards[1], reward2, sizeof(reward2), false, client);
		PrintCenterText(client, "%t", "UsedScrapperCollectors", itemName, reward1, reward2);
	}
	else if (rewardCount == 1 && rewards[0] == Item_HauntedKey)
	{
		PrintCenterText(client, "%t", "UsedScrapperHaunted", itemName);
	}
	else if (rewardCount == 1)
	{
		GetItemName(rewards[0], reward1, sizeof(reward1), false, client);
		PrintCenterText(client, "%t", "UsedScrapper", itemName, reward1);
	}
	
	EmitSoundToClient(client, SND_USE_SCRAPPER);
}

void Scrapper_OnMapStart()
{
	PrecacheModel2(MODEL_SCRAPPER, true);
}

static void OnCreate(RF2_Object_Scrapper scrapper)
{
	scrapper.DisallowNonSurvivorMinions = true;
	scrapper.SetModel(MODEL_SCRAPPER);
	scrapper.HookInteract(Scrapper_OnInteract);
	scrapper.TextZOffset = 35.0;
	scrapper.SetWorldText("Call for Medic to scrap your items!");
	scrapper.SetObjectName("Scrapper");
}

static Action Scrapper_OnInteract(int client, RF2_Object_Scrapper scrapper)
{
	RF2_Object_Scrapper.ShowScrapMenu(client);
	return Plugin_Handled;
}

public int Menu_ItemScrapper(Menu menu, MenuAction action, int param1, int param2)
{
	switch (action)
	{
		case MenuAction_Select:
		{
			g_iPlayerLastScrapMenuItem[param1] = GetMenuSelectionPosition();
			char info[32];
			menu.GetItem(param2, info, sizeof(info));
			int item = StringToInt(info);
			if (StrEqual(info, "autoscrapper"))
			{
				g_bAutoScrapSavedMenu[param1] = false;
				ShowAutoScrapperMenu(param1);
			}
			else if (strcmp2(info, "scrap_collectors"))
			{
				int total, count;
				TFClassType class = TF2_GetPlayerClass(param1);
				for (int i = 1; i < GetTotalItems(); i++)
				{
					if (GetItemQuality(i) != Quality_Collectors || !PlayerHasItem(param1, i, true))
						continue;
					
					if (GetCollectorItemClass(i) == class)
						continue;
					
					count = GetPlayerItemCount(param1, i, true);
					GiveItem(param1, i, -count);
					total += count;
				}
				
				if (total <= 0)
				{
					EmitSoundToClient(param1, SND_NOPE);
					PrintCenterText(param1, "%t", "NoCollectorItems");
					return 0;
				}
				
				ArrayList itemList = new ArrayList();
				int randomItem;
				int itemCount[MAX_ITEMS];
				for (int i = 1; i <= total; i++)
				{
					randomItem = GetRandomCollectorItem(class);
					GiveItem(param1, randomItem, 1, true);
					itemCount[randomItem]++;
					if (itemList.FindValue(randomItem) == -1)
					{
						itemList.Push(randomItem);
					}
				}
				
				char itemName[64];
				for (int i = 0; i < itemList.Length; i++)
				{
					randomItem = itemList.Get(i);
					GetItemName(randomItem, itemName, sizeof(itemName));
					RF2_PrintToChat(param1, "%t", "ReceivedCollectorItem", itemCount[randomItem], itemName);
				}
				
				EmitSoundToClient(param1, SND_USE_SCRAPPER);
				g_iPlayerCollectorSwapCount[param1]++;
				RF2_Object_Scrapper.ShowScrapMenu(param1, false);
				delete itemList;
			}
			else if (item != Item_Null && PlayerHasItem(param1, item, true) && GetItemQuality(item) != Quality_Strange)
			{
				if (IsEquipmentItem(item))
				{
					g_iPlayerEquipmentItem[param1] = Item_Null;
				}
				else
				{
					GiveItem(param1, item, -1);
				}
				
				int rewards[2];
				int rewardCount = GetScrapRewards(item, rewards);
				for (int i = 0; i < rewardCount; i++)
					GiveItem(param1, rewards[i], 1, true);
				
				PrintScrapResult(param1, item, rewards, rewardCount);
				RF2_Object_Scrapper.ShowScrapMenu(param1, false);
			}
		}
		case MenuAction_Cancel:
		{
			g_iPlayerLastScrapMenuItem[param1] = 0;
		}
		case MenuAction_End:
		{
			delete menu;
		}
	}
	
	return 0;
}

public int Menu_SavedItemScrapper(Menu menu, MenuAction action, int param1, int param2)
{
	switch (action)
	{
		case MenuAction_Select:
		{
			g_iPlayerLastScrapMenuItem[param1] = GetMenuSelectionPosition();
			char info[32];
			menu.GetItem(param2, info, sizeof(info));
			int item = StringToInt(info);
			if (StrEqual(info, "autoscrapper"))
			{
				g_bAutoScrapSavedMenu[param1] = true;
				ShowAutoScrapperMenu(param1);
				return 0;
			}
			int index = FindSavedInventoryIndex(param1);
			if (!g_bWaitingForPlayers || index == -1 || !SavedInventoryHasItem(index, item))
				return 0;
			
			if (IsEquipmentItem(item))
			{
				g_iSaveDataEquipmentItem[index] = Item_Null;
			}
			else
			{
				g_iSaveDataItem[index][item]--;
			}
			
			int rewards[2];
			int rewardCount = GetScrapRewards(item, rewards);
			for (int i = 0; i < rewardCount; i++)
				g_iSaveDataItem[index][rewards[i]]++;
			
			PrintScrapResult(param1, item, rewards, rewardCount);
			RF2_Object_Scrapper.ShowSavedScrapMenu(param1, false);
		}
		case MenuAction_Cancel:
		{
			g_iPlayerLastScrapMenuItem[param1] = 0;
		}
		case MenuAction_End:
		{
			delete menu;
		}
	}
	
	return 0;
}

// Use the same eligible item pool for settings and automatic processing.
bool IsScrappableItem(int item)
{
	if (item <= Item_Null || item >= GetTotalItems() || IsScrapItem(item)
		|| GetItemQuality(item) == Quality_Community || GetItemQuality(item) == Quality_Strange)
		return false;

	int rewards[2];
	return (g_bItemInDropPool[item] || g_bItemForceShowInInventory[item]) && GetScrapRewards(item, rewards) > 0;
}

static void AddAutoScrapperMenuItem(Menu menu, int client)
{
	char display[128];
	FormatEx(display, sizeof(display), "%T", "AutoScrapper", client);
	menu.InsertItem(0, "autoscrapper", display, IsAutoScrapReady(client) ? ITEMDRAW_DEFAULT : ITEMDRAW_DISABLED);
}

static void ShowAutoScrapperMenu(int client, int position=0)
{
	Menu menu = new Menu(Menu_AutoScrapper);
	menu.SetTitle("%T", "AutoScrapperTitle", client);
	menu.ExitBackButton = true;
	ArrayList items = GetSortedItemList(true, false);
	char info[8], display[160], name[64], quality[32];
	for (int i = 0; i < items.Length; i++)
	{
		int item = items.Get(i);
		if (!IsScrappableItem(item))
			continue;

		IntToString(item, info, sizeof(info));
		GetItemName(item, name, sizeof(name), false, client);
		GetQualityName(GetItemQuality(item), quality, sizeof(quality), client);
		FormatEx(display, sizeof(display), "[%s] %s (%s)", IsAutoScrapEnabled(client, item) ? "X" : " ", name, quality);
		menu.AddItem(info, display, IsAutoScrapReady(client) ? ITEMDRAW_DEFAULT : ITEMDRAW_DISABLED);
	}
	delete items;
	menu.DisplayAt(client, position, MENU_TIME_FOREVER);
}

public int Menu_AutoScrapper(Menu menu, MenuAction action, int client, int selection)
{
	if (action == MenuAction_Select)
	{
		char info[8];
		menu.GetItem(selection, info, sizeof(info));
		int item = StringToInt(info);
		if (IsScrappableItem(item))
			ToggleAutoScrap(client, item);
		ShowAutoScrapperMenu(client, GetMenuSelectionPosition());
	}
	else if (action == MenuAction_Cancel && selection == MenuCancel_ExitBack)
	{
		g_iPlayerLastScrapMenuItem[client] = 0;
		if (g_bAutoScrapSavedMenu[client])
			RF2_Object_Scrapper.ShowSavedScrapMenu(client, false);
		else
			RF2_Object_Scrapper.ShowScrapMenu(client, false);
	}
	else if (action == MenuAction_End)
	{
		delete menu;
	}
	return 0;
}

static void RunAutoScrapper(int client, bool saved)
{
	if (!IsAutoScrapReady(client) || (saved ? !g_bWaitingForPlayers : !IsPlayerSurvivor(client)))
		return;

	int index = saved ? FindSavedInventoryIndex(client) : -1;
	if (saved && index == -1)
		return;

	int total, rewardTotals[MAX_ITEMS];
	for (int item = 1; item < GetTotalItems(); item++)
	{
		if (!IsScrappableItem(item) || !IsAutoScrapEnabled(client, item))
			continue;

		int count;
		if (saved)
			count = IsEquipmentItem(item) ? view_as<int>(g_iSaveDataEquipmentItem[index] == item) : g_iSaveDataItem[index][item];
		else
			count = IsEquipmentItem(item) ? view_as<int>(g_iPlayerEquipmentItem[client] == item) : GetPlayerItemCount(client, item, true);
		if (count <= 0)
			continue;

		if (saved)
		{
			if (IsEquipmentItem(item))
				g_iSaveDataEquipmentItem[index] = Item_Null;
			else
				g_iSaveDataItem[index][item] = 0;
		}
		else
			GiveItem(client, item, -count);

		int rewards[2];
		int rewardCount = GetScrapRewards(item, rewards);
		for (int i = 0; i < rewardCount; i++)
			rewardTotals[rewards[i]] += count;
		total += count;
	}

	// Grant after scanning, so scrap output can never be processed again.
	for (int item = 1; item < GetTotalItems(); item++)
	{
		if (rewardTotals[item] <= 0)
			continue;
		if (saved)
			g_iSaveDataItem[index][item] += rewardTotals[item];
		else
			GiveItem(client, item, rewardTotals[item], true);
	}
	if (total > 0)
	{
		EmitSoundToClient(client, SND_USE_SCRAPPER);
		RF2_PrintToChat(client, "%t", "AutoScrapperResult", total);
	}
}
