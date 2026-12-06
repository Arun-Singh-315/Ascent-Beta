package com.arun.ascent

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.HydrationRecord
import androidx.health.connect.client.records.SleepSessionRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.records.metadata.Metadata
import androidx.health.connect.client.request.AggregateGroupByPeriodRequest
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import androidx.health.connect.client.units.Volume
import java.time.Instant
import java.time.LocalDateTime
import java.time.Period
import java.time.ZoneId

/**
 * Health Connect, read and written only when the person turns it on in
 * Ascent: steps and sleep are read, water Ascent logs is written. Health
 * Connect needs Android 8 (API 26); older phones report "unavailable".
 */
object HealthBridge {
    private const val PROVIDER = "com.google.android.apps.healthdata"

    val PERMISSIONS: Set<String> = setOf(
        HealthPermission.getReadPermission(StepsRecord::class),
        HealthPermission.getReadPermission(SleepSessionRecord::class),
        HealthPermission.getWritePermission(HydrationRecord::class),
    )

    /** "available", "needsInstall" or "unavailable". */
    fun status(ctx: Context): String {
        if (Build.VERSION.SDK_INT < 26) return "unavailable"
        return when (HealthConnectClient.getSdkStatus(ctx, PROVIDER)) {
            HealthConnectClient.SDK_AVAILABLE -> "available"
            HealthConnectClient.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED -> "needsInstall"
            else -> "unavailable"
        }
    }

    private fun client(ctx: Context) = HealthConnectClient.getOrCreate(ctx)

    /** The permissions given, as "steps", "sleep" and "water". */
    fun names(granted: Set<String>): List<String> = buildList {
        if (HealthPermission.getReadPermission(StepsRecord::class) in granted) add("steps")
        if (HealthPermission.getReadPermission(SleepSessionRecord::class) in granted) add("sleep")
        if (HealthPermission.getWritePermission(HydrationRecord::class) in granted) add("water")
    }

    suspend fun granted(ctx: Context): List<String> =
        if (status(ctx) != "available") emptyList()
        else names(client(ctx).permissionController.getGrantedPermissions())

    /** Steps per day ("2026-12-06" → 5400) for the days in [from, to). */
    suspend fun stepsByDay(ctx: Context, fromMillis: Long, toMillis: Long): Map<String, Long> {
        val zone = ZoneId.systemDefault()
        val from = LocalDateTime.ofInstant(Instant.ofEpochMilli(fromMillis), zone)
        val to = LocalDateTime.ofInstant(Instant.ofEpochMilli(toMillis), zone)
        val buckets = client(ctx).aggregateGroupByPeriod(
            AggregateGroupByPeriodRequest(
                metrics = setOf(StepsRecord.COUNT_TOTAL),
                timeRangeFilter = TimeRangeFilter.between(from, to),
                timeRangeSlicer = Period.ofDays(1),
            ),
        )
        return buckets.associate { b ->
            b.startTime.toLocalDate().toString() to (b.result[StepsRecord.COUNT_TOTAL] ?: 0L)
        }
    }

    /** Sleep sessions overlapping [from, to), as [startMillis, endMillis]. */
    suspend fun sleep(ctx: Context, fromMillis: Long, toMillis: Long): List<List<Long>> {
        val res = client(ctx).readRecords(
            ReadRecordsRequest(
                SleepSessionRecord::class,
                TimeRangeFilter.between(Instant.ofEpochMilli(fromMillis), Instant.ofEpochMilli(toMillis)),
            ),
        )
        return res.records.map { listOf(it.startTime.toEpochMilli(), it.endTime.toEpochMilli()) }
    }

    /** Writes water logs; the same log id always updates the same record. */
    suspend fun writeWater(ctx: Context, logs: List<Map<String, Any>>) {
        if (logs.isEmpty()) return
        val zone = ZoneId.systemDefault()
        val records = logs.map { l ->
            val at = Instant.ofEpochMilli((l["at"] as Number).toLong())
            val offset = zone.rules.getOffset(at)
            HydrationRecord(
                startTime = at,
                startZoneOffset = offset,
                endTime = at.plusSeconds(60),
                endZoneOffset = offset,
                volume = Volume.milliliters((l["ml"] as Number).toDouble()),
                metadata = Metadata.manualEntry(
                    clientRecordId = "ascent_water_${(l["id"] as Number).toLong()}",
                    clientRecordVersion = 1L,
                ),
            )
        }
        client(ctx).insertRecords(records)
    }

    /** Removes water records Ascent wrote, by log id. */
    suspend fun deleteWater(ctx: Context, ids: List<Long>) {
        if (ids.isEmpty()) return
        client(ctx).deleteRecords(
            HydrationRecord::class,
            recordIdsList = emptyList(),
            clientRecordIdsList = ids.map { "ascent_water_$it" },
        )
    }

    /** Health Connect's own screen, or its store page when it's missing. */
    fun open(ctx: Context) {
        val intent = if (status(ctx) == "available") {
            Intent(HealthConnectClient.ACTION_HEALTH_CONNECT_SETTINGS)
        } else {
            Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=$PROVIDER&url=healthconnect%3A%2F%2Fonboarding"))
        }
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try { ctx.startActivity(intent) } catch (e: Exception) {
            ctx.startActivity(
                Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=$PROVIDER"))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
        }
    }

    suspend fun revoke(ctx: Context) {
        if (status(ctx) == "available") client(ctx).permissionController.revokeAllPermissions()
    }
}
