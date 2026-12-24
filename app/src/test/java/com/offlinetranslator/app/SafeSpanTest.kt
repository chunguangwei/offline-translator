package com.offlinetranslator.app

import org.junit.Assert.assertEquals
import org.junit.Test

class SafeSpanTest {
    @Test fun flat() = assertEquals(0..900, safeSpan(900, emptyList()))
    @Test fun centeredCrease() = assertEquals(0..450, safeSpan(900, listOf(450..450)))
    @Test fun hingeGap() = assertEquals(320..900, safeSpan(900, listOf(300..320)))
    @Test fun twoHinges() = assertEquals(290..630, safeSpan(900, listOf(630..645, 275..290)))
    @Test fun staleBounds() = assertEquals(0..380, safeSpan(380, listOf(450..450)))
}
