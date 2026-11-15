import dev.docorg.docorg.ExperimentalReminderRule;
import java.time.LocalDate;

/** Host calendar checks against the actual compiled Android Kotlin class. */
class ExperimentalReminderScheduleTest {
    private static int checks;
    private static void due(String first, String repeat, String today, String expected) {
        var rule = new ExperimentalReminderRule("backup", LocalDate.parse(first), repeat);
        var actual = rule.latestDue(LocalDate.parse(today));
        if (!java.util.Objects.equals(actual, expected == null ? null : LocalDate.parse(expected))) {
            throw new AssertionError(first + "/" + repeat + "/" + today + ": " + actual);
        }
        checks++;
    }
    public static void main(String[] args) {
        due("2026-11-15", "once", "2026-11-14", null);
        due("2026-11-15", "once", "2026-12-31", "2026-11-15");
        due("2026-11-15", "daily", "2027-01-01", "2027-01-01");
        due("2026-11-15", "weekly", "2026-11-21", "2026-11-15");
        due("2026-11-15", "weekly", "2026-11-22", "2026-11-22");
        due("2026-01-31", "monthly", "2026-02-27", "2026-01-31");
        due("2026-01-31", "monthly", "2026-02-28", "2026-02-28");
        due("2028-01-31", "monthly", "2028-02-29", "2028-02-29");
        due("2026-01-31", "monthly", "2026-03-01", "2026-02-28");
        due("2026-01-31", "monthly", "2026-03-31", "2026-03-31");
        due("2026-12-31", "monthly", "2027-01-31", "2027-01-31");
        due("2000-01-01", "weekly", "9999-12-31", "9999-12-25");
        var once = new ExperimentalReminderRule("backup", LocalDate.of(2026, 11, 15), "once");
        if (once.nextToDeliver(LocalDate.of(2026, 12, 1), LocalDate.of(2026, 11, 15)) != null) throw new AssertionError("Completed once reminder still scheduled");
        checks++;
        if (!once.nextToDeliver(LocalDate.of(2026, 12, 1), null).equals(LocalDate.of(2026, 12, 1))) throw new AssertionError("Missed reminder lost");
        checks++;
        var weekly = new ExperimentalReminderRule("backup", LocalDate.of(2026, 11, 15), "weekly");
        if (!weekly.nextToDeliver(LocalDate.of(2026, 11, 15), LocalDate.of(2026, 11, 15)).equals(LocalDate.of(2026, 11, 22))) throw new AssertionError("Weekly did not advance");
        checks++;
        if (!weekly.nextToDeliver(LocalDate.of(2026, 11, 10), LocalDate.of(2026, 11, 22)).equals(LocalDate.of(2026, 11, 29))) throw new AssertionError("Clock rollback duplicated delivery");
        checks++;
        for (String repeat : new String[]{"", "hourly", "MONTHLY"}) {
            try { new ExperimentalReminderRule("backup", LocalDate.of(2026, 1, 1), repeat); throw new AssertionError("Accepted invalid repeat"); }
            catch (IllegalArgumentException expected) { checks++; }
        }
        try { new ExperimentalReminderRule("person-name", LocalDate.of(2026, 1, 1), "once"); throw new AssertionError("Accepted name as ID"); }
        catch (IllegalArgumentException expected) { checks++; }
        String id = "0123456789abcdef0123456789abcdef";
        for (String opaque : new String[]{id, "trip:" + id, "task:" + id + ":" + id}) {
            new ExperimentalReminderRule(opaque, LocalDate.of(2026, 1, 1), "once");
            checks++;
        }
        for (String invalid : new String[]{"trip:", "trip:" + id + ":" + id, "task:" + id,
                "task:" + id + ":family-name", "TASK:" + id + ":" + id, id.toUpperCase()}) {
            try { new ExperimentalReminderRule(invalid, LocalDate.of(2026, 1, 1), "once"); throw new AssertionError("Accepted invalid namespace"); }
            catch (IllegalArgumentException expected) { checks++; }
        }
        System.out.println("PASS: " + checks + " native calendar/bounds checks");
    }
}
