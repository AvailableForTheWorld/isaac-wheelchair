-- Native Repentance+ quality-4 members from itempools.xml and items_metadata.xml.
-- These lists let the reward use the correct source pool even when it is empty.
return {
    [ItemPoolType.POOL_TREASURE] = {
        4, 12, 52, 105, 108, 114, 149, 168, 169, 223, 245, 292, 313, 395, 531, 581, 625, 678, 723,
    },
    [ItemPoolType.POOL_DEVIL] = { 114, 118, 292, 360, 441, 477, 698, 706 },
    [ItemPoolType.POOL_ANGEL] = { 108, 182, 313, 331, 415, 477, 643, 691 },
    [ItemPoolType.POOL_SECRET] = { 168, 489, 625, 628, 636, 664, 689, 691, 711, 723 },
    [ItemPoolType.POOL_ULTRA_SECRET] = { 12, 105, 118, 182, 531, 678, 706, 711 },
}
