#if defined _goomba_included_
    #endinput
#endif
#define _goomba_included_

// RF2 uses GoombaRework's original-compatible callback interface only.
forward Action OnStomp(int attacker, int victim, float &damageMultiplier, float &damageBonus, float &jumpPower);
forward int OnStompPost(int attacker, int victim, float damageMultiplier, float damageBonus, float jumpPower);
