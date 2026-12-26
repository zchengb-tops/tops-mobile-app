package cn.zchengb.infohub

import kotlinx.coroutines.runBlocking
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.json.JSONArray
import org.junit.Assert.*
import org.junit.Test

class ContractsTest {
    @Test
    fun catalogKeepsUnknownFieldsOptOutAndRss() {
        val stored =
            decodeChannels(
                """[{"id":"rss1","title":"A","isRss":true,"rssUrl":"https://example.org/feed","enable":true},
            {"channelCode":"sina","title":"微博","enable":false,"custom":{"v":3}},
            {"id":"aiNews","title":"保留","enable":true}]"""
            )
        val remote =
            listOf("sina", "applePodcasts", "preciousMetals", "polymarket", "codexRadar").map {
                Channel(
                    Json()
                        .put("channelCode", it)
                        .put("isExtensionEnabled", true)
                        .put("isDefaultSubscribed", true)
                )
            }
        val merged = mergeCatalog(stored, remote)
        assertEquals(merged.map { it.id }, mergeCatalog(merged, remote).map { it.id })
        assertEquals(listOf("featured", "rss1", "sina", "aiNews"), merged.take(4).map { it.id })
        assertEquals(3, merged[2].raw.obj("custom").getInt("v"))
        assertFalse(merged[2].enabled)
        assertFalse(merged[3].supported)
        assertEquals("金银市场", merged.find { it.code == "preciousMetals" }?.title)
        assertEquals(merged.size, decodeChannels(encodeChannels(merged)).size)
        assertTrue(merged.first { it.code == "applePodcasts" }.raw.getBoolean("enable"))
        assertEquals(19, defaultChannels().size)
        assertEquals(builtinNames.keys - "featured", sections.values.flatten().toSet())
        assertEquals("rss:https://example.org/feed", merged[1].key)
    }

    @Test
    fun badCloudRowsNeverReplaceLocal() {
        assertThrows(Exception::class.java) { decodeChannels("[null]") }
        assertThrows(Exception::class.java) { decodeChannels("""[{"id":"sina"},{"id":"sina"}]""") }
        assertThrows(Exception::class.java) {
            decodeChannels("""[{"id":"r","title":"x","isRss":true,"rssUrl":"file:///x"}]""")
        }
        assertNull(Json("""{"sina":[{},{"title":"a"}]}""").validItems("sina"))
        assertNotNull(Json("""{"sina":[]}""").validItems("sina"))
    }

    @Test
    fun overviewMergesLegacyGroupsAndPreservesHiddenSources() {
        val raw =
            Json(
                """{"order":["听听看看","市场动态"],"hidden":["技术榜单"],"hiddenChannels":["sina"],
            "hiddenDetails":["stock:行情"],"showSectionTitles":true}"""
            )
        val parsed = Overview.parse(raw)
        assertEquals("影音生活", parsed.order.first())
        assertEquals(5, parsed.order.distinct().size)
        assertTrue("codexRadar" in parsed.hiddenChannels)
        val channel = defaultChannels().first { it.id == "stock" }
        assertFalse(parsed.includes(channel))
        val next = parsed.toggle(channel)
        assertTrue(next.includes(channel))
        assertEquals(next, Overview.parse(next.json()))
        assertThrows(Exception::class.java) { Overview.parse(Json()) }
    }

    @Test
    fun checksVersionsByPlatformVersionThenBuild() {
        assertTrue(newerVersion("1.10", 1, "1.4", 26))
        assertFalse(newerVersion("1.3", 999, "1.4", 26))
        assertTrue(newerVersion("1.4.0", 27, "1.4", 26))
        assertFalse(newerVersion("1.4", 26, "1.4", 26))
        assertFalse(newerVersion("bad", 27, "1.4", 26))
    }

    @Test
    fun safeLinksAndPodcastIdentity() {
        for (url in
            listOf(
                "about:blank",
                "intent://reader",
                "data:text/html,abc",
                "https://a:b@example.com",
                "file:///tmp/x",
            )) assertNull(url.web())
        val row =
            Json(
                """{"id":"13","title":"test","showTitle":"show","rank":1,"url":"https://podcasts.apple.com/cn/test?i=13","mediaUrl":"https://localhost/foo"}"""
            )
        val data =
            Json()
                .put("episodes", JSONArray().put(row).put(row).put(row.copyJson().put("id", "14")))
        val episode = data.appleEpisodes().single()
        assertEquals("show", episode.text("author"))
        assertNull(episode.audio())
        assertEquals(
            "https://example.org/icon.jpg",
            Json().put("thumbnail", "../icon.jpg").thumbnail("https://example.org/news/rss"),
        )
    }

    @Test
    fun benchmarkKeepsMissingMetricsAndTies() {
        val data =
            Json(
                """{"charts":[{"key":"intelligence","points":[{"label":"A","value":80},{"label":"B","value":80},{"label":"C","value":76}]},
            {"key":"cost","points":[{"label":"B","value":2},{"label":"A","value":0},{"label":"D","value":-1}]}]}"""
            )
        val models = benchmark(data)
        assertEquals(3, models.size)
        assertEquals(listOf(1, 1, 3), models.map { it.readings["intelligence"]?.rank })
        assertEquals(1, models.first().readings["cost"]?.rank)
        assertEquals("—", models.last().format("cost"))
        assertEquals("$0.000", models.first().format("cost"))
    }

    @Test
    fun radarDoesNotConvertMissingPriceToZero() {
        val raw =
            Json(
                """{"comprehensive_points":[{"model":"a","effort":"high","iq":"91.5"},{"model":"a","effort":"high","iq":50},{"model":"b","effort":"low","iq":"NaN"}]}"""
            )
        val point = radar(raw).values.single().single()
        assertEquals(91.5, point.iq, .001)
        assertNull(point.usd)
    }

    @Test
    fun metalWindowsShareTicksWithoutInventingMissingPrices() {
        val data =
            Json(
                """{"goldUsdOz":{"prices":{"2026-01-01":7,"2026-12-03":10,"2026-12-04":11},"sourceUrl":"https://invalid.example"},
           "silverUsdOz":{"prices":{"2026-12-02":1,"2026-12-03":2}}}"""
            )
        val month = Metals(data, "1M")
        assertEquals(3, month.timeline.size)
        val london = month.markets.first()
        assertNull(london.ratio(london.latest?.time))
        assertEquals(5.0, london.ratio(month.timeline[1].time)!!, .01)
        assertNull(london.lines[0].source)
        assertEquals(10.0, london.lines[0].change(11.0), .00001)
        assertEquals(4, Metals(data, "ALL").timeline.size)
        assertThrows(Exception::class.java) { Metals(data, "1D") }
    }

    @Test
    fun intradayRejectsBadSymbolsFutureAndInvalidQuotes() {
        val raw =
            Json(
                """{"date":"2026-12-12","timeZone":"Asia/Shanghai","series":{
            "goldUsdOz":{"symbol":"XAU","prices":{"2026-12-11T09:30":30,"2026-12-11T13:15":33,"2026-12-12T09:00":0,"2026-12-15T01:02":50}},
            "silverUsdOz":{"symbol":"bad","prices":{"2026-12-12T11:45":100}}}}"""
            )
        val data = Metals(raw, "1D")
        assertTrue(data.previous)
        assertEquals(2, data.timeline.size)
        assertEquals(30.0, data.timeline.first().price, .01)
    }

    @Test
    fun intradayCitiesUseIndividualDatesAndWidths() {
        val raw =
            Json(
                """{"date":"2026-12-12","timeZone":"Asia/Shanghai","series":{
          "goldUsdOz":{"symbol":"XAU","prices":{"2026-12-12T00:15":45,"2026-12-12T03:00":46}},
          "goldCnyGram":{"symbol":"Au(T+D)","prices":{"2026-12-11T11:00":34,"2026-12-11T14:00":33}}}}"""
            )
        val data = Metals(raw, "1D")
        assertFalse(data.previous)
        assertEquals(4, data.timeline.size)
        for (market in data.markets) {
            val ticks = data.axis(market)
            assertEquals(2, ticks.size)
            assertEquals(.01f, data.x(ticks.first().time, ticks), .001f)
            assertEquals(.99f, data.x(ticks.last().time, ticks), .001f)
        }
    }

    @Test
    fun readerKeepsQueryAndFragmentAndRejectsDeviceLinks() {
        assertEquals(
            "https://example.org/path?q=test#item",
            "http://example.org/path?q=test#item".readerUrl(),
        )
        assertNull("content://example.invalid/secret".readerUrl())
        assertNull("intent://example.invalid/foo".readerUrl())
    }

    @Test
    fun rssDatesUseLocalCalendarAndPropertiesFallback() {
        val late = Json().put("publishDate", "2026-12-11T23:30:00Z")
        val early = Json().put("properties", Json().put("publishTime", "2026-12-12T01:00:00Z"))
        assertTrue(listOf(late, early).sameDay(beijing))
        assertFalse(listOf(late, early).sameDay(java.time.ZoneOffset.UTC))
        assertFalse(listOf(late, Json()).sameDay(beijing))
    }

    @Test
    fun metalUpdateTimeExcludesMissingAndOutOfRangeSeries() {
        val data =
            Json(
                """{
            "goldUsdOz":{"fetchedAt":"2026-12-14T07:29:01Z","prices":{"2026-12-10":11,"2026-12-11":12}},
            "silverUsdOz":{"fetchedAt":"2026-12-14T07:31:02Z","prices":{"2026-08-10":1,"2026-08-11":2}},
            "goldCnyGram":{"fetchedAt":"2026-12-14T07:40:00Z","prices":{}}
        }"""
            )
        assertEquals(dateLabel("2026-12-14T07:29:01Z"), Metals(data, "1M").time)
        assertEquals(dateLabel("2026-12-14T07:31:02Z"), Metals(data, "1Y").time)
    }

    @Test
    fun marketTagsAndInvalidEntries() {
        val payload =
            Json(
                """{"events":[{"slug":"good","title":"ok","categories":["tech"],"outcomes":[{"label":"yes","probability":0.6},{"label":"x","probability":3}]},
            {"slug":"../","title":"bad","outcomes":[{"label":"ok","probability":0.2}]}]}"""
            )
        assertEquals(1, payload.marketEvents("tech").single().outcomes.size)
        assertTrue(payload.marketEvents("ai").isEmpty())
        assertFalse(validCursor.matches("../evil"))
        assertTrue(validCursor.matches("b10_Yg=="))
    }

    @Test
    fun heatmapUsesEntireBounds() {
        val tiles = stockTiles(listOf(2.0, 4.0, 1.0, 7.0), Tile(0, 0, 345, 603))
        assertEquals(4, tiles.size)
        assertEquals(345 * 603, tiles.sumOf { it.w * it.h })
    }

    @Test
    fun credentialsStayOnAccountEndpointsAndConflictsAreRecognized() {
        MockWebServer().use { server ->
            server.start()
            val api = Api(server.url("/api/").toString())
            server.enqueue(MockResponse().setBody("""{"events":[]}"""))
            server.enqueue(MockResponse().setResponseCode(409))
            server.enqueue(MockResponse().setResponseCode(401))
            runBlocking { api.events("all", null) }
            val public = server.takeRequest()
            assertEquals("/polymarket/api/events", public.path)
            assertNull(public.getHeader("Authorization"))
            assertThrows(IllegalArgumentException::class.java) {
                runBlocking { api.request("normal-news", session = "fixture") }
            }
            val error =
                assertThrows(HubError::class.java) {
                    runBlocking {
                        api.request("user/overview-settings", Json(), "fixture", method = "PUT")
                    }
                }
            assertEquals(409, error.status)
            val request = server.takeRequest()
            assertEquals("PUT", request.method)
            assertTrue(request.getHeader("Authorization") != null)
            assertEquals(
                401,
                assertThrows(HubError::class.java) {
                        runBlocking { api.request("user/me", session = "fixture") }
                    }
                    .status,
            )
        }
    }
}
