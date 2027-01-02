// The built web game (tools/stage-game.mjs --android puts it in src/main/assets/game), delivered with the install.
plugins {
    id("com.android.asset-pack")
}

assetPack {
    packName.set("game")
    dynamicDelivery {
        deliveryType.set("install-time")
    }
}
