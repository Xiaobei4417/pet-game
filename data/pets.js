// 由 data/pets.json 自动同步生成，供本地双击 HTML 直接读取。
window.PET_CONFIG = {
  "version": 2,
  "defaultPlayerTeam": ["aquafennec", "sproutling"],
  "defaultEnemyTeam": ["pyrofox", "umbracat"],
  "pets": {
    "aquafennec": {
      "id": "aquafennec",
      "name": "碧波狐",
      "evolvedName": "沧澜碧波狐",
      "element": "water",
      "maxEnergy": 6,
      "evolveCost": 3,
      "assetKeyBase": "pet_water_1",
      "assetKeyEvo": "pet_water_2",
      "skillName": "潮汐涌动",
      "desc": "造成 10 点伤害，随机将 4 颗非水属性棋子转化为水棋子。",
      "evolvedSkillName": "潮汐涌动+",
      "evolvedDesc": "造成 15 点伤害，随机将 6 颗非水属性棋子转化为水棋子。",
      "skill": {
        "type": "damage_and_convert",
        "damage": 10,
        "evoDamage": 15,
        "convertType": "water",
        "convertCount": 4,
        "evoConvertCount": 6,
        "avoidFruit": true
      }
    },
    "pyrofox": {
      "id": "pyrofox",
      "name": "炽焰狐",
      "evolvedName": "烈焰炽焰狐",
      "element": "fire",
      "maxEnergy": 8,
      "evolveCost": 3,
      "assetKeyBase": "pet_fire_1",
      "assetKeyEvo": "pet_fire_2",
      "skillName": "烈焰柱",
      "desc": "造成 15 点伤害，随机爆破棋盘 1 整列棋子（触发收集与连消）。",
      "evolvedSkillName": "烈焰柱+",
      "evolvedDesc": "造成 25 点伤害，随机爆破棋盘 1 整列棋子（触发收集与连消）。",
      "skill": {
        "type": "damage_and_blast_cols",
        "damage": 15,
        "evoDamage": 25,
        "cols": 1,
        "evoCols": 1,
        "beamColor": "rgba(255, 118, 56, 0.85)"
      }
    },
    "sproutling": {
      "id": "sproutling",
      "name": "青叶芽",
      "evolvedName": "森冠青叶芽",
      "element": "grass",
      "maxEnergy": 6,
      "evolveCost": 3,
      "assetKeyBase": "pet_grass_1",
      "assetKeyEvo": "pet_grass_2",
      "skillName": "光合治愈",
      "desc": "造成 10 点伤害，并回复自身 5 点血量。",
      "evolvedSkillName": "光合治愈+",
      "evolvedDesc": "造成 15 点伤害，并回复自身 10 点血量。",
      "skill": {
        "type": "damage_and_heal",
        "damage": 10,
        "evoDamage": 15,
        "heal": 5,
        "evoHeal": 10
      }
    },
    "lumibunny": {
      "id": "lumibunny",
      "name": "圣光兔",
      "evolvedName": "辉光圣光兔",
      "element": "light",
      "maxEnergy": 6,
      "evolveCost": 3,
      "assetKeyBase": "pet_light_1",
      "assetKeyEvo": "pet_light_2",
      "skillName": "圣光爆裂",
      "desc": "造成 10 点伤害，随机爆破棋盘上一个 2×2 区域（4 格）。",
      "evolvedSkillName": "圣光爆裂+",
      "evolvedDesc": "造成 15 点伤害，随机爆破棋盘上一个 2×3 区域（6 格）。",
      "skill": {
        "type": "damage_and_blast_area",
        "damage": 10,
        "evoDamage": 15,
        "areaRows": 2,
        "evoAreaRows": 2,
        "areaCols": 2,
        "evoAreaCols": 3,
        "beamColor": "rgba(255, 224, 102, 0.88)"
      }
    },
    "umbracat": {
      "id": "umbracat",
      "name": "幽影喵",
      "evolvedName": "暗月幽影喵",
      "element": "dark",
      "maxEnergy": 7,
      "evolveCost": 3,
      "assetKeyBase": "pet_dark_1",
      "assetKeyEvo": "pet_dark_2",
      "skillName": "暗影汲取",
      "desc": "造成 10 点伤害，从能量最高的敌方宠物吸取 1 点能量，转移给自己。",
      "evolvedSkillName": "暗影汲取+",
      "evolvedDesc": "造成 15 点伤害，从能量最高的敌方宠物吸取 2 点能量，转移给自己。",
      "skill": {
        "type": "damage_and_drain",
        "damage": 10,
        "evoDamage": 15,
        "drain": 1,
        "evoDrain": 2,
        "target": "self"
      }
    }
  }
};
