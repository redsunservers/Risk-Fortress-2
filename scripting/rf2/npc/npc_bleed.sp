#pragma semicolon 1
#pragma newdecls required


#define NPC_BLEED_TICK_INTERVAL 0.5
#define NPC_BLEED_TICK_DAMAGE 4.0
#define NPC_BLEED_PARTICLE "blood_impact_red_01"

static ArrayList g_hNpcBleeds;
static int g_iNpcHeadshotTarget[MAXPLAYERS] = {INVALID_ENT, ...};
static float g_flNpcHeadshotTime[MAXPLAYERS];
static float g_flNpcBleedEffectTime[MAX_EDICTS];

static const char g_szBleedNpcClassnames[][] =
{
	"tank_boss",
	"rf2_tank_boss_badass",
	"rf2_npc_false_providence",
	"rf2_npc_major_shocks"
};

bool CanNpcBleed(int entity)
{
	if (entity <= MaxClients || !IsValidEntity2(entity))
		return false;
	
	return IsTank(entity) || RF2_Providence(entity).IsValid() || RF2_MajorShocks(entity).IsValid();
}

bool IsNpcBleeding(int entity)
{
	if (!g_hNpcBleeds)
		return false;
	
	int ref = EntIndexToEntRef(entity);
	float gameTime = GetGameTime();
	for (int i = 0; i < g_hNpcBleeds.Length; i++)
	{
		float endTime = g_hNpcBleeds.Get(i, 2);
		if (g_hNpcBleeds.Get(i, 0) == ref && gameTime < endTime)
			return true;
	}
	
	return false;
}

void MakeNpcBleed(int entity, int attacker, float duration, int weapon=INVALID_ENT)
{
	if (duration <= 0.0 || !IsValidClient(attacker) || !CanNpcBleed(entity))
		return;
	
	if (GetEntTeam(entity) == GetClientTeam(attacker))
		return;
	
	if (!g_hNpcBleeds)
	{
		g_hNpcBleeds = new ArrayList(5);
	}
	
	int ref = EntIndexToEntRef(entity);
	int userid = GetClientUserId(attacker);
	int weaponRef = weapon > 0 ? EntIndexToEntRef(weapon) : INVALID_ENT;
	float gameTime = GetGameTime();
	float endTime = gameTime + duration;
	for (int i = 0; i < g_hNpcBleeds.Length; i++)
	{
		if (g_hNpcBleeds.Get(i, 0) != ref || g_hNpcBleeds.Get(i, 1) != userid || g_hNpcBleeds.Get(i, 4) != weaponRef)
			continue;
		
		float oldEndTime = g_hNpcBleeds.Get(i, 2);
		if (endTime > oldEndTime)
		{
			g_hNpcBleeds.Set(i, endTime, 2);
			return;
		}
	}
	
	int index = g_hNpcBleeds.Push(ref);
	g_hNpcBleeds.Set(index, userid, 1);
	g_hNpcBleeds.Set(index, endTime, 2);
	g_hNpcBleeds.Set(index, gameTime + NPC_BLEED_TICK_INTERVAL, 3);
	g_hNpcBleeds.Set(index, weaponRef, 4);
}

void MakeNpcsBleedInRadius(int attacker, const float pos[3], float radius, float duration)
{
	if (!IsValidClient(attacker))
		return;
	
	float npcPos[3];
	for (int i = 0; i < sizeof(g_szBleedNpcClassnames); i++)
	{
		int entity = INVALID_ENT;
		while ((entity = FindEntityByClassname(entity, g_szBleedNpcClassnames[i])) != INVALID_ENT)
		{
			GetEntPos(entity, npcPos, true);
			if (GetVectorDistance(pos, npcPos, true) > sq(radius))
				continue;
			
			TR_TraceRayFilter(pos, npcPos, MASK_PLAYERSOLID_BRUSHONLY, RayType_EndPoint, TraceFilter_WallsOnly);
			if (!TR_DidHit())
			{
				MakeNpcBleed(entity, attacker, duration);
			}
		}
	}
}

void NpcBleed_OnHeadshot(int attacker, int victim)
{
	g_iNpcHeadshotTarget[attacker] = EntIndexToEntRef(victim);
	g_flNpcHeadshotTime[attacker] = GetGameTime();
}

void NpcBleed_OnDamaged(int victim, int attacker, int inflictor, int weapon, bool validWeapon, int damageType, float proc)
{
	bool headshot = g_iNpcHeadshotTarget[attacker] == EntIndexToEntRef(victim) && g_flNpcHeadshotTime[attacker] == GetGameTime();
	if (headshot)
	{
		g_iNpcHeadshotTarget[attacker] = INVALID_ENT;
	}
	
	if (PlayerHasItem(attacker, Item_Antlers) && inflictor != victim)
	{
		float chance = GetItemMod(Item_Antlers, 0) * proc;
		if (RandChanceFloatEx(attacker, 0.001, 1.0, chance))
		{
			MakeNpcBleed(victim, attacker, GetItemMod(Item_Antlers, 1));
		}
	}
	
	if ((damageType & DMG_CRIT) && PlayerHasItem(attacker, Item_Executioner)
		&& g_flPlayerNextExecutionerBleedTime[attacker] <= GetTickedTime())
	{
		if (RandChanceFloatEx(attacker, 0.001, 1.0, GetItemMod(Item_Executioner, 0) * proc))
		{
			MakeNpcBleed(victim, attacker, GetItemMod(Item_Executioner, 1));
			g_flPlayerNextExecutionerBleedTime[attacker] = GetTickedTime()+0.2;
		}
	}
	
	if ((damageType & DMG_MELEE) && PlayerHasItem(attacker, Item_HorrificHeadsplitter))
	{
		MakeNpcBleed(victim, attacker, GetItemMod(Item_HorrificHeadsplitter, 2));
	}
	
	if (headshot && PlayerHasItem(attacker, ItemSniper_Bloodhound) && CanUseCollectorItem(attacker, ItemSniper_Bloodhound))
	{
		int stacks = GetItemModInt(ItemSniper_Bloodhound, 0) + CalcItemModInt(attacker, ItemSniper_Bloodhound, 1, -1);
		for (int i = 1; i <= stacks; i++)
		{
			MakeNpcBleed(victim, attacker, GetItemMod(ItemSniper_Bloodhound, 2));
		}
		
		if (stacks >= 20)
		{
			TriggerAchievement(attacker, ACHIEVEMENT_BLOODHOUND);
		}
	}
	
	if (validWeapon)
	{
		float duration = TF2Attrib_HookValueFloat(0.0, "bleeding_duration", weapon);
		if (duration > 0.0)
		{
			MakeNpcBleed(victim, attacker, duration, weapon);
		}
	}
}

void NpcBleed_Think()
{
	if (!g_hNpcBleeds || g_hNpcBleeds.Length == 0)
		return;
	
	float gameTime = GetGameTime();
	for (int i = g_hNpcBleeds.Length - 1; i >= 0; i--)
	{
		int entity = EntRefToEntIndex(g_hNpcBleeds.Get(i, 0));
		int attacker = GetClientOfUserId(g_hNpcBleeds.Get(i, 1));
		float endTime = g_hNpcBleeds.Get(i, 2);
		if (entity == INVALID_ENT || attacker == 0 || !IsClientInGame(attacker) || gameTime >= endTime
			|| GetEntProp(entity, Prop_Data, "m_iHealth") <= 0 || GetEntTeam(entity) == GetClientTeam(attacker))
		{
			g_hNpcBleeds.Erase(i);
			continue;
		}
		
		float nextTick = g_hNpcBleeds.Get(i, 3);
		if (gameTime < nextTick)
			continue;
		
		nextTick += NPC_BLEED_TICK_INTERVAL;
		if (nextTick <= gameTime)
		{
			nextTick = gameTime + NPC_BLEED_TICK_INTERVAL;
		}
		
		g_hNpcBleeds.Set(i, nextTick, 3);
		DealNpcBleedDamage(entity, attacker);
	}
}

static void DealNpcBleedDamage(int entity, int attacker)
{
	float bonus = 1.0;
	bonus += CalcItemMod(attacker, Item_Antlers, 2);
	if (CanUseCollectorItem(attacker, ItemSniper_Bloodhound))
	{
		bonus += CalcItemMod(attacker, ItemSniper_Bloodhound, 3);
	}
	
	bonus += CalcItemMod(attacker, Item_Executioner, 4);
	float pos[3];
	GetEntPos(entity, pos, true);
	int oldHealth = GetEntProp(entity, Prop_Data, "m_iHealth");
	float oldProc = g_flDamageProc;
	g_flDamageProc = 0.0;
	RF_TakeDamage(entity, attacker, attacker, NPC_BLEED_TICK_DAMAGE * bonus, DMG_SLASH|DMG_PREVENT_PHYSICS_FORCE, _, _, _, pos, TF_CUSTOM_BLEEDING);
	g_flDamageProc = oldProc;
	
	if (IsValidEntity2(entity) && GetEntProp(entity, Prop_Data, "m_iHealth") < oldHealth)
	{
		ShowNpcBleedEffect(entity, attacker, pos);
	}
}

static void ShowNpcBleedEffect(int entity, int attacker, const float center[3])
{
	if (entity < 0 || entity >= MAX_EDICTS)
		return;
	
	float gameTime = GetGameTime();
	if (g_flNpcBleedEffectTime[entity] == gameTime)
		return;
	
	g_flNpcBleedEffectTime[entity] = gameTime;
	float eyePos[3], pos[3];
	GetClientEyePosition(attacker, eyePos);
	TR_ClipRayToEntity(eyePos, center, MASK_SOLID, RayType_EndPoint, entity);
	if (TR_DidHit() && !TR_StartSolid())
	{
		TR_GetEndPosition(pos);
	}
	else
	{
		CopyVectors(center, pos);
	}
	
	TE_TFParticle(NPC_BLEED_PARTICLE, pos);
}
