-- Engine stand-ins only; native API signatures were checked in the installed JAR.
local F = {created=0}
local slots = {
 CAR15_Integrated_Stock_Deployed='StockIntegrated', Underbarrel_Close='UnderbarrelChamber', CAR15_M203_Integrated='Underbarrel',
 AK_Mount='RailUp', ElcanX2_Scope='Scope', AK_Muzzle_Mount_Device='CanonMount', ['PBS-1_Suppressor']='Canon',
 Bolt_Lock='Bolt', Picatinny_Rail_Up='RailUp', Picatinny_Rail_Down='RailDown', Picatinny_Rail_Left='RailLeft',
 Picatinny_Rail_Right='RailRight', MK2_Foregrip='Foregrip', SR7_Light='LightRifle', AimRight_Laser='LaserRifle',
 AR_Muzzle_Mount_Device='CanonMount', NDR_Suppressor='Canon'
}
function instanceof(item, class) return item.class == class end
function instanceItem(fullType)
 F.created=F.created+1
 if F.guard then F.guard() end
 if F.throwType == fullType then error('factory failed') end
 local short=fullType:match('%.(.+)$')
 local firearm = short=='AK74' or short=='CAR15'
 local magazine = short:find('Magazine') ~= nil
 local caliber=short=='CAR15' or short:find('556x45') and '556x45' or '545x39'
 if short=='CAR15' then caliber='556x45' end
 local bullet='SWMG.'..caliber..'_Bullet'
 local item={fullType=fullType, class=firearm and 'HandWeapon' or ((magazine or slots[short]) and 'WeaponPart' or 'InventoryItem'),
  slot=magazine and 'Clip' or slots[short], max=short:find('150') and 150 or (short:find('100') and 100 or 30),
  rounds=7, data={AmmoList={'old'}}, parts={}, chamber=true}
 function item:getFullType() return self.fullType end
 function item:getPartType() return F.wrongSlot and "InvalidSlot" or self.slot end
 function item:getMaxAmmo() return self.max end
 function item:setMaxAmmo(n) self.max=n end
 function item:getCurrentAmmoCount() return self.rounds end
 function item:setCurrentAmmoCount(n) self.rounds=n end
 function item:getAmmoType() return {getItemKey=function() return F.badAmmo and 'Base.Wrong' or bullet end} end
 function item:getModData() return self.data end
 function item:getMountOn() error("native MountOn must not gate fixed configurations") end
 function item:getWeaponPart(slot) return self.parts[slot] end
 function item:detachWeaponPart(part) self.parts[part.slot]=nil end
 function item:attachWeaponPart(part) if not F.ignoreAttach then self.parts[part.slot]=part end end
 function item:setCondition(n) self.condition=n end
 function item:getConditionMax() return 15 end
 function item:setMagazineType(v) self.magazine=v end
 function item:getMagazineType() return self.magazine end
 function item:setContainsClip(v) self.clip=v end
 function item:isContainsClip() return self.clip end
 function item:setRoundChambered(v) self.chamber=v end
 function item:isRoundChambered() return self.chamber end
 return item
end
return F
