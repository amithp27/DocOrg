package dev.docorg.docorg

import java.time.LocalDate
import java.time.temporal.ChronoUnit

/** Calendar arithmetic, separately testable without Android or wallet access. */
internal data class ExperimentalReminderRule(val id: String, val first: LocalDate, val repeat: String) {
    init {
        require(id == "backup" || Regex("^(?:[0-9a-f]{32}|trip:[0-9a-f]{32}|task:[0-9a-f]{32}:[0-9a-f]{32})$").matches(id))
        require(first.year in 1..9999)
        require(repeat in setOf("once", "daily", "weekly", "monthly"))
    }
    val identity: String get() = "$id|$first|$repeat"

    fun nextOnOrAfter(day: LocalDate): LocalDate? {
        if (day <= first) return first
        val result = when (repeat) {
            "once" -> return null
            "daily" -> day
            "weekly" -> first.plusDays((ChronoUnit.DAYS.between(first, day) + 6) / 7 * 7)
            else -> {
                val months = ChronoUnit.MONTHS.between(first.withDayOfMonth(1), day.withDayOfMonth(1))
                val candidate = first.plusMonths(months)
                if (candidate < day) first.plusMonths(months + 1) else candidate
            }
        }
        return result.takeIf { it.year <= 9999 }
    }

    fun nextToDeliver(today: LocalDate, delivered: LocalDate?): LocalDate? {
        val latest = latestDue(today)
        if (latest != null && (delivered == null || delivered < latest)) return today
        if (delivered?.year == 9999 && delivered.monthValue == 12 && delivered.dayOfMonth == 31) return null
        val start = if (delivered != null && delivered >= today) delivered.plusDays(1) else today
        return nextOnOrAfter(start)
    }

    fun latestDue(today: LocalDate): LocalDate? {
        if (today < first) return null
        return when (repeat) {
            "once" -> first
            "daily" -> today
            "weekly" -> first.plusDays(ChronoUnit.DAYS.between(first, today) / 7 * 7)
            else -> {
                val months = ChronoUnit.MONTHS.between(first.withDayOfMonth(1), today.withDayOfMonth(1))
                val candidate = first.plusMonths(months)
                if (candidate > today) first.plusMonths(months - 1) else candidate
            }
        }
    }
}
