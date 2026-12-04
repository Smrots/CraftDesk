-- CraftDesk Storage 0.2.0: configurable single-ingredient recipes.
-- Each input and output must be unique; counts must be positive integers.
-- Defaults: Mystical Agriculture recipes in FTB Evolution 2.
-- Check JEI before using with a different pack/version.
return {
    {input = "mysticalagriculture:iron_essence", cost = 8,
     output = "minecraft:iron_ingot", yield = 6, label = "Iron Ingot"},
    {input = "mysticalagriculture:gold_essence", cost = 8,
     output = "minecraft:gold_ingot", yield = 4, label = "Gold Ingot"},
    {input = "mysticalagriculture:diamond_essence", cost = 9,
     output = "minecraft:diamond", yield = 1, label = "Diamond"},
    {input = "mysticalagriculture:netherite_essence", cost = 8,
     output = "minecraft:netherite_ingot", yield = 1, label = "Netherite Ingot"},
}
