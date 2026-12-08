#pragma semicolon 1
#pragma newdecls required

#define MODEL_SCRAPPER "models/props_trainyard/blast_furnace_skybox002.mdl"
static CEntityFactory g_Factory;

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
		Menu menu = new Menu(Menu_ItemScrapper);
		menu.SetTitle("%T", "ScrapTitle", client);
		int count, item;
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
			count++;
		}

		delete itemList;
		if (count > 0)
		{
			menu.DisplayAt(client, g_iPlayerLastScrapMenuItem[client], 12);
		}
		else if (message)
		{
			EmitSoundToClient(client, SND_NOPE);
			PrintCenterText(client, "%t", "NothingToScrap");
		}
	}
	
	// Pre-round: scraps the player's saved inventory directly
	public static void ShowSavedScrapMenu(int client, bool message=true)
	{
		int index = FindSavedInventoryIndex(client);
		Menu menu = new Menu(Menu_SavedItemScrapper);
		menu.SetTitle("%T", "ScrapTitle", client);
		int count, item;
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
			count++;
		}
		
		delete itemList;
		if (count > 0)
		{
			menu.DisplayAt(client, g_iPlayerLastScrapMenuItem[client], 12);
		}
		else
		{
			delete menu;
			if (message)
			{
				EmitSoundToClient(client, SND_NOPE);
				PrintCenterText(client, "%t", "NothingToScrap");
			}
		}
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
			if (strcmp2(info, "scrap_collectors"))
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
			char info[8];
			menu.GetItem(param2, info, sizeof(info));
			int item = StringToInt(info);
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
