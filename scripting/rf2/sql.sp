#pragma semicolon 1
#pragma newdecls required

static Database g_hDataBase;
static bool g_bIsDataBaseCached[MAXPLAYERS];
static bool g_bMySQL;
ArrayList g_hObtainedItems[MAXPLAYERS];
static StringMap g_mAutoScrap[MAXPLAYERS];
static bool g_bAutoScrapLoaded[MAXPLAYERS];
static int g_iDataBaseRetryCount[MAXPLAYERS];

void CreateSQL()
{
	Database base;
	char error[512];
	if (SQL_CheckConfig("rf2_database"))
	{
		base = SQL_Connect("rf2_database", true, error, sizeof(error));
		if (!base)
		{
			LogError(error);
			return;
		}
	}
	else
	{
		base = SQLite_UseDatabase("rf2_database", error, sizeof(error));
		if (!base)
		{
			LogError(error);
			return;
		}
	}

	char driver[16];
	base.Driver.GetIdentifier(driver, sizeof(driver));
	g_bMySQL = StrEqual(driver, "mysql");

	Transaction action = new Transaction();
	char formatter[1024];

	char name[64];
	for (int i = 0; i < MAX_ACHIEVEMENTS; i++)
	{
		GetAchievementInternalName(i, name, sizeof(name));
		FormatEx(formatter, sizeof(formatter), "CREATE TABLE IF NOT EXISTS %s ("
		... "steamid INTEGER PRIMARY KEY, "
		... "progress INTEGER NOT NULL);", name);
		action.AddQuery(formatter);
	}

	action.AddQuery("CREATE TABLE IF NOT EXISTS rf2_autoscrap (steamid INTEGER NOT NULL, item VARCHAR(64) NOT NULL, PRIMARY KEY (steamid, item));");
	base.Execute(action, Database_Success, Database_FailHandle, base);
	RegAdminCmd("rf2_transfer_database", Command_TransferDatabase, ADMFLAG_ROOT);
}

static void Database_Success(Database db, any data, int numQueries, DBResultSet[] results, any[] queryData)
{
	g_hDataBase = data;
	CreateItemTables();
	for (int i = 1; i <= MaxClients; i++)
	{
		if (IsClientAuthorized(i))
		{
			OnClientAuthorized(i, NULL_STRING);
		}
	}
}

static void Database_Fail(Database db, any data, int numQueries, const char[] error, int failIndex, any[] queryData)
{
	LogError(error);
}

// MySQL keeps the higher value so a late write from another server can't lower progress
static void FormatUpsert(char[] buffer, int size, const char[] table, const char[] column, int id, int value)
{
	if (g_bMySQL)
	{
		FormatEx(buffer, size, "INSERT INTO %s (steamid, %s) VALUES (%d, %d) "
		... "ON DUPLICATE KEY UPDATE %s = GREATEST(%s, %d);",
			table, column, id, value, column, column, value);
	}
	else
	{
		FormatEx(buffer, size, "INSERT INTO %s (steamid, %s) VALUES (%d, %d)"
		... "ON CONFLICT (steamid) DO UPDATE SET %s = %d WHERE steamid = %d;",
			table, column, id, value, column, value, id);
	}
}

static void Database_FailHandle(Database db, any data, int numQueries, const char[] error, int failIndex, any[] queryData)
{
	LogError(error);
	Handle hndl = data;
	if (hndl != null)
	{
		CloseHandle(hndl);
	}
}

static void Database_RetryClient(Database db, any data, int numQueries, const char[] error, int failIndex, any[] queryData)
{
	int client = GetClientOfUserId(data);
	if (IsValidClient(client))
	{
		g_iDataBaseRetryCount[client]++;
		float delay = fmin(5.0 * float(g_iDataBaseRetryCount[client]), 60.0);
		CreateTimer(delay, Timer_DatabaseRetryClient, data, TIMER_FLAG_NO_MAPCHANGE);
	}

	LogError(error);
}

static void Timer_DatabaseRetryClient(Handle timer, int userid)
{
	int client = GetClientOfUserId(userid);
	if (IsValidClient(client))
	{
		Database_LoadClient(client);
	}
}

public void OnClientAuthorized(int client, const char[] auth)
{
	g_bIsDataBaseCached[client] = false;
	g_iDataBaseRetryCount[client] = 0;
	if (g_hObtainedItems[client])
	{
		delete g_hObtainedItems[client];
	}
	
	Database_LoadClient(client);
}

static void Database_LoadClient(int client)
{
	ResetAchievementProgress(client);
	ResetAutoScrapPreferences(client);
	if (!g_hDataBase || IsFakeClient(client))
	{
		return;
	}

	int id = GetSteamAccountID(client);
	if (id == 0)
	{
		return;
	}

	char query[128];
	FormatEx(query, sizeof(query), "SELECT item FROM rf2_autoscrap WHERE steamid = %d;", id);
	g_hDataBase.Query(Database_SetupAutoScrap, query, GetClientUserId(client));

	Transaction action = new Transaction();
	char formatter[256], name[64];
	for (int i = 0; i < MAX_ACHIEVEMENTS; i++)
	{
		GetAchievementInternalName(i, name, sizeof(name));
		FormatEx(formatter, sizeof(formatter), "SELECT progress FROM %s WHERE steamid = %d;", name, id);
		action.AddQuery(formatter, i);
	}
	g_hDataBase.Execute(action, Database_SetupAchievements, _, GetClientUserId(client));

	action = new Transaction();
	for (int i = 1; i < GetTotalItems(); i++)
	{
		FormatEx(formatter, sizeof(formatter), "SELECT obtained FROM ITEM_%s WHERE steamid = %d;", g_szItemSectionName[i], id);
		action.AddQuery(formatter, i);
	}
	g_hDataBase.Execute(action, Database_SetupItems, Database_RetryClient, GetClientUserId(client));
}

static void Database_SetupAchievements(Database db, any data, int numQueries, DBResultSet[] results, any[] queryData)
{
	int client = GetClientOfUserId(data);
	if (client <= 0 || client > MaxClients)
	{
		return;
	}

	char formatter[256];
	for (int i = 0; i < MAX_ACHIEVEMENTS; i++)
	{
		GetAchievementInternalName(queryData[i], formatter, sizeof(formatter));
		if (results[i] == null || !results[i].MoreRows)
		{
			continue;
		}

		if (results[i].FetchRow())
		{
			SetAchievementProgress(client, i, results[i].FetchInt(0), false);
		}
	}
}

static void Database_SetupItems(Database db, any data, int numQueries, DBResultSet[] results, any[] queryData)
{
	int client = GetClientOfUserId(data);
	if (client <= 0 || client > MaxClients)
	{
		return;
	}

	// Items can be reloaded while the query runs; trust queryData, not GetTotalItems()
	for (int i = 0; i < numQueries; i++)
	{
		int item = queryData[i];
		if (results[i] == null || item <= Item_Null || item >= GetTotalItems())
		{
			continue;
		}
		
		if (results[i].FetchRow())
		{
			if (g_hObtainedItems[client] == null)
			{
				g_hObtainedItems[client] = new ArrayList(ByteCountToCells(64));
			}
			
			g_hObtainedItems[client].PushString(g_szItemSectionName[item]);
		}
	}

	g_bIsDataBaseCached[client] = true;
}

void DataBase_OnDisconnected(int client)
{
	ResetAutoScrapPreferences(client);
	if (!g_hDataBase || IsFakeClient(client) || !g_bIsDataBaseCached[client])
	{
		if (g_hObtainedItems[client])
		{
			delete g_hObtainedItems[client];
		}

		return;
	}

	int id = GetSteamAccountID(client);
	if (id == 0)
	{
		if (g_hObtainedItems[client])
		{
			delete g_hObtainedItems[client];
		}

		return;
	}

	Transaction action = new Transaction();
	char formatter[256], table[80];
	char name[64];
	for (int i = 0; i < MAX_ACHIEVEMENTS; i++)
	{
		GetAchievementInternalName(i, name, sizeof(name));
		int value = GetAchievementProgress(client, i);
		if (value <= 0)
		{
			continue;
		}

		FormatUpsert(formatter, sizeof(formatter), name, "progress", id, value);
		action.AddQuery(formatter);
	}

	for (int i = 1; i < GetTotalItems(); i++)
	{
		int index = -1;
		if (g_hObtainedItems[client])
		{
			index = g_hObtainedItems[client].FindString(g_szItemSectionName[i]);
		}

		if (index == -1)
		{
			continue;
		}

		FormatEx(table, sizeof(table), "ITEM_%s", g_szItemSectionName[i]);
		FormatUpsert(formatter, sizeof(formatter), table, "obtained", id, 1);

		action.AddQuery(formatter);
	}

	g_hDataBase.Execute(action, _, Database_Fail, _, DBPrio_High);
	g_bIsDataBaseCached[client] = false;
	if (g_hObtainedItems[client])
	{
		delete g_hObtainedItems[client];
	}
}

void UpdateSQLAchievement(int client, int achievement, int value)
{
	if (!g_hDataBase || IsFakeClient(client) || !g_bIsDataBaseCached[client])
	{
		return;
	}

	int id = GetSteamAccountID(client);
	if (id == 0)
	{
		return;
	}

	Transaction action = new Transaction();
	char formatter[256];
	char name[64];
	GetAchievementInternalName(achievement, name, sizeof(name));
	FormatUpsert(formatter, sizeof(formatter), name, "progress", id, value);

	action.AddQuery(formatter);
	g_hDataBase.Execute(action, _, Database_Fail, _, DBPrio_High);
}

ArrayList GetItemLogSQL(int client)
{
	return g_hObtainedItems[client];
}

void AddItemToSQL(int client, int item)
{
	if (!g_hDataBase || IsFakeClient(client) || !g_bIsDataBaseCached[client])
	{
		return;
	}
	
	int id = GetSteamAccountID(client);
	if (id == 0)
	{
		return;
	}

	Transaction action = new Transaction();
	char formatter[256], table[80];
	FormatEx(table, sizeof(table), "ITEM_%s", g_szItemSectionName[item]);
	FormatUpsert(formatter, sizeof(formatter), table, "obtained", id, 1);
	action.AddQuery(formatter);
	g_hDataBase.Execute(action, _, Database_Fail, _, DBPrio_High);
	if (g_hObtainedItems[client] == null)
	{
		g_hObtainedItems[client] = new ArrayList(ByteCountToCells(64));
	}
	g_hObtainedItems[client].PushString(g_szItemSectionName[item]);
}

void CreateItemTablesIfConnected()
{
	if (g_hDataBase)
		CreateItemTables();
}

void CreateItemTables()
{
	Transaction action = new Transaction();
	char formatter[1024];
	for (int i = 1; i < GetTotalItems(); i++)
	{
		FormatEx(formatter, sizeof(formatter), "CREATE TABLE IF NOT EXISTS ITEM_%s ("
		... "steamid INTEGER PRIMARY KEY, "
		... "obtained INTEGER NOT NULL);", g_szItemSectionName[i]);
		action.AddQuery(formatter);
	}
	
	g_hDataBase.Execute(action, _, Database_FailHandle);
}

static Action Command_TransferDatabase(int client, int args)
{
	DoDatabaseTransfer();
	return Plugin_Handled;
}

static void DoDatabaseTransfer()
{
	char formatter[1024], name[64];
	Transaction action = new Transaction();
	for (int i = 0; i < MAX_ACHIEVEMENTS; i++)
	{
		GetAchievementInternalName(i, name, sizeof(name));
		FormatEx(formatter, sizeof(formatter), "SELECT * FROM achievements WHERE name = '%s';", name);
		action.AddQuery(formatter);
	}
	
	g_hDataBase.Execute(action, Database_TransferAchievements, Database_Fail);
}

static void Database_TransferAchievements(Database db, any data, int numQueries, DBResultSet[] results, any[] queryData)
{
	Transaction action;
	int index = 0;
	char formatter[1024], name[64];
	PrintToServer("Starting executing");
	while (index < MAX_ACHIEVEMENTS && results[index].MoreRows && results[index].FetchRow())
	{
		PrintToServer("%i", index);
		int progress = results[index].FetchInt(2);
		int steamid = results[index].FetchInt(0);
		if (action == null)
		{
			action = new Transaction();
		}
		GetAchievementInternalName(index, name, sizeof(name));
		FormatEx(formatter, sizeof(formatter), "INSERT INTO %s (steamid, progress) VALUES (%d, %d)", name, steamid, progress);
		action.AddQuery(formatter);
		FormatEx(formatter, sizeof(formatter), "DELETE FROM achievements WHERE steamid = %d AND name = '%s';", steamid, name);
		action.AddQuery(formatter);
		index++;
	}
	PrintToServer("Executing transfers");

	g_hDataBase.Execute(action, Database_TransferSuccess, Database_Fail);
}

static void Database_TransferSuccess(Database db, any data, int numQueries, DBResultSet[] results, any[] queryData)
{
	PrintToServer("Done");
	DoDatabaseTransfer();
}

static void Database_SetupAutoScrap(Database db, DBResultSet results, const char[] error, any userid)
{
	int client = GetClientOfUserId(userid);
	if (!client)
		return;
	if (!results)
	{
		LogError("Autoscrapper preferences: %s", error);
		return;
	}

	delete g_mAutoScrap[client];
	g_mAutoScrap[client] = new StringMap();
	char key[64];
	while (results.FetchRow())
	{
		results.FetchString(0, key, sizeof(key));
		g_mAutoScrap[client].SetValue(key, true);
	}
	g_bAutoScrapLoaded[client] = true;
}

bool IsAutoScrapEnabled(int client, int item)
{
	int enabled;
	return g_bAutoScrapLoaded[client] && g_mAutoScrap[client]
		&& g_mAutoScrap[client].GetValue(g_szItemSectionName[item], enabled);
}

void ToggleAutoScrap(int client, int item)
{
	if (!g_bAutoScrapLoaded[client] || !g_hDataBase)
		return;

	char key[129], query[384];
	g_hDataBase.Escape(g_szItemSectionName[item], key, sizeof(key));
	if (IsAutoScrapEnabled(client, item))
	{
		g_mAutoScrap[client].Remove(g_szItemSectionName[item]);
		FormatEx(query, sizeof(query), "DELETE FROM rf2_autoscrap WHERE steamid = %d AND item = '%s';", GetSteamAccountID(client), key);
	}
	else
	{
		g_mAutoScrap[client].SetValue(g_szItemSectionName[item], true);
		FormatEx(query, sizeof(query), "REPLACE INTO rf2_autoscrap (steamid, item) VALUES (%d, '%s');", GetSteamAccountID(client), key);
	}
	g_hDataBase.Query(Database_AutoScrapSaved, query, _, DBPrio_High);
}

static void Database_AutoScrapSaved(Database db, DBResultSet results, const char[] error, any data)
{
	if (!results)
		LogError("Saving autoscrapper preferences: %s", error);
}

bool IsAutoScrapReady(int client)
{
	return g_bAutoScrapLoaded[client];
}

void ResetAutoScrapPreferences(int client)
{
	delete g_mAutoScrap[client];
	g_bAutoScrapLoaded[client] = false;
}
