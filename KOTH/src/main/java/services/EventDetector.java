package services;

import helpers.SqlConnectorCommentaryTable;
import model.RaceEvent;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * Live survivor-event detection (Commentary M3, design doc §4.3). Reads the
 * current game + picks state from the DB and emits RaceEvents. Stateless —
 * the scheduler dedupes against the commentary table (idx_dedupe) so the same
 * (week, game, eventType) never fires twice no matter how often this runs.
 *
 * DB conventions honored here:
 *  - game.status carries raw ESPN values (STATUS_*); finals also accept the
 *    legacy 'Final'/'F/OT' forms (same forgiveness as isWinningPick)
 *  - game.period is a numeric string ("1".."4", "5"+ = OT)
 *  - game.displayClock is "M:SS"
 *  - pointSpread is home-relative (negative = home favored); the sign is not
 *    fully trusted upstream, so UPSET_ALERT requires a clear |spread| >= 3
 *  - a tie is a loss
 */
@Service
public class EventDetector {

    @Autowired
    private SqlConnectorCommentaryTable commentaryTable;

    @Autowired
    private PoolOutcomeService poolOutcomeService;

    /** gameId carried by pool-level events (POOL_WON / POT_SPLIT), which belong to no single game. */
    public static final int POOL_EVENT_GAME_ID = 0;

    /**
     * Detect events for the week. snarkLevel gates GAME_FINAL_WIN (design:
     * "optional at high snark only").
     */
    public List<RaceEvent> detect(int season, int week, int snarkLevel) {
        List<Map<String, Object>> picks = commentaryTable.getWeekPicksWithGameState(season, week);
        if (picks.isEmpty()) return new ArrayList<>();

        List<Map<String, Object>> standings = commentaryTable.getSeasonStandings(season);
        Map<String, Integer> remainingByUsername = new LinkedHashMap<>();
        for (Map<String, Object> s : standings) {
            remainingByUsername.put((String) s.get("username"), (Integer) s.get("remaining"));
        }

        // Aggregate affected users per (eventType, gameId) so one game emits one
        // event per type with all affected users (affectedUserIds is a list).
        Map<String, EventDraft> drafts = new LinkedHashMap<>();
        Map<Integer, Boolean> dramaCache = new LinkedHashMap<>();

        for (Map<String, Object> p : picks) {
            String status = (String) p.get("status");
            boolean isFinal = isFinal(status);
            boolean isLive = isLive(status);
            if (!isFinal && !isLive) continue;

            int gameId = (Integer) p.get("gameId");
            String selected = (String) p.get("selectedTeam");
            String home = (String) p.get("homeTeamName");
            String away = (String) p.get("awayTeamName");
            int homeScore = (Integer) p.get("homeScore");
            int awayScore = (Integer) p.get("awayScore");
            int periodNum = parseIntSafe((String) p.get("period"));
            int clockSeconds = parseClockSeconds((String) p.get("displayClock"));
            Double spread = (Double) p.get("pointSpread");

            boolean pickedHome = selected != null && selected.equals(home);
            int pickScore = pickedHome ? homeScore : awayScore;
            int oppScore = pickedHome ? awayScore : homeScore;
            int margin = pickScore - oppScore;

            int userId = (Integer) p.get("idUser");
            String firstName = (String) p.get("firstName");
            String username = (String) p.get("username");
            String gameLine = away + " " + awayScore + " @ " + home + " " + homeScore;

            if (isLive) {
                // TROUBLE: trailing by 10+ in Q4
                if (periodNum == 4 && margin <= -10) {
                    add(drafts, RaceEvent.EventType.TROUBLE, gameId, userId, firstName,
                        gameLine + ", Q4 " + p.get("displayClock") + ". " + firstName
                        + " picked " + selected + ", trailing by " + (-margin) + ".");
                }
                // UPSET_ALERT: clear favorite (|spread| >= 3) that users picked is
                // trailing with 7:30 or less left in Q4 (or in OT) — late enough to matter
                boolean lateQ4 = (periodNum == 4 && clockSeconds >= 0 && clockSeconds <= 450) || periodNum > 4;
                if (lateQ4 && spread != null && Math.abs(spread) >= 3) {
                    String favorite = spread < 0 ? home : away;
                    boolean pickedFavorite = selected != null && selected.equals(favorite);
                    boolean favoriteTrailing = (spread < 0) ? homeScore < awayScore : awayScore < homeScore;
                    if (pickedFavorite && favoriteTrailing) {
                        add(drafts, RaceEvent.EventType.UPSET_ALERT, gameId, userId, firstName,
                            gameLine + ", Q" + periodNum + ". " + selected + " were favored by "
                            + Math.abs(spread) + " and are trailing. " + firstName + " picked them.");
                    }
                }
                // LATE_DRAMA: one-score game inside 2:00 of Q4/OT with a fate riding on it
                if (periodNum >= 4 && clockSeconds >= 0 && clockSeconds <= 120
                        && Math.abs(homeScore - awayScore) <= 8) {
                    add(drafts, RaceEvent.EventType.LATE_DRAMA, gameId, userId, firstName,
                        gameLine + ", " + (periodNum > 4 ? "OT" : "Q4") + " " + p.get("displayClock")
                        + " — one-score game. " + firstName + "'s pick (" + selected + ") hangs on this.");
                }
            }

            if (isFinal) {
                if (margin > 0 && margin <= 3) {
                    // NARROW_SURVIVAL: won by a field goal or less
                    add(drafts, RaceEvent.EventType.NARROW_SURVIVAL, gameId, userId, firstName,
                        "FINAL: " + gameLine + ". " + firstName + "'s " + selected
                        + " survived by " + margin + ".");
                } else if (margin > 3 && (snarkLevel >= 8 || dramaPreceded(season, week, gameId, dramaCache))) {
                    // GAME_FINAL_WIN: clean win — high snark only, EXCEPT when live commentary
                    // already covered this game (drama/trouble/upset): then it's the closure.
                    boolean closure = dramaPreceded(season, week, gameId, dramaCache);
                    add(drafts, RaceEvent.EventType.GAME_FINAL_WIN, gameId, userId, firstName,
                        "FINAL: " + gameLine + ". " + firstName + "'s " + selected
                        + " won comfortably by " + margin + "."
                        + (closure ? " (Earlier live commentary sweated this game — this is the resolution.)" : ""));
                } else if (margin <= 0) {
                    // Loss or tie (a tie is a loss). ELIMINATION when it ends the user's
                    // season (remaining now 0); otherwise PICK_LOST — a burned life, closure
                    // for any earlier drama, but the player is still standing.
                    Integer remaining = remainingByUsername.get(username);
                    String how = (margin == 0) ? "TIED (a tie is a loss)" : "lost by " + (-margin);
                    if (remaining != null && remaining == 0) {
                        add(drafts, RaceEvent.EventType.ELIMINATION, gameId, userId, firstName,
                            "FINAL: " + gameLine + ". " + firstName + "'s " + selected + " " + how
                            + " — that was their last pick. " + firstName + " is OUT of the pool for the season.");
                    } else {
                        String lives = remaining == null ? "" : " " + firstName + " has " + remaining
                            + (remaining == 1 ? " life" : " lives") + " left.";
                        add(drafts, RaceEvent.EventType.PICK_LOST, gameId, userId, firstName,
                            "FINAL: " + gameLine + ". " + firstName + "'s " + selected + " " + how
                            + " — one life burned, still in the pool." + lives);
                    }
                }
            }
        }

        // LAST_STAND: exactly one non-final game left this week, and 2+ alive
        // users have diverging picks riding on it.
        detectLastStand(season, week, picks, remainingByUsername, drafts);

        // The pool itself: has it just been won, or could this week still end in a split?
        applyPoolOutcome(season, week, drafts);

        List<RaceEvent> events = new ArrayList<>();
        for (EventDraft d : drafts.values()) {
            events.add(new RaceEvent(d.type, d.gameId, d.userIds, d.description.toString()));
        }
        return events;
    }

    private void detectLastStand(int season, int week, List<Map<String, Object>> picks,
                                 Map<String, Integer> remainingByUsername,
                                 Map<String, EventDraft> drafts) {
        List<Map<String, Object>> games = commentaryTable.getWeekGameStates(season, week);
        if (games.isEmpty()) return;

        Integer lastGameId = null;
        int nonFinal = 0;
        for (Map<String, Object> g : games) {
            if (!isFinal((String) g.get("status"))) {
                nonFinal++;
                lastGameId = (Integer) g.get("gameId");
            }
        }
        if (nonFinal != 1 || lastGameId == null) return;

        // Alive users with picks on the last game, by team
        Map<String, List<String>> teamToNames = new LinkedHashMap<>();
        List<Integer> userIds = new ArrayList<>();
        for (Map<String, Object> p : picks) {
            if (!lastGameId.equals(p.get("gameId"))) continue;
            Integer remaining = remainingByUsername.get((String) p.get("username"));
            if (remaining == null || remaining <= 0) continue;
            teamToNames.computeIfAbsent((String) p.get("selectedTeam"), k -> new ArrayList<>())
                       .add((String) p.get("firstName"));
            int id = (Integer) p.get("idUser");
            if (!userIds.contains(id)) userIds.add(id);
        }
        if (userIds.size() < 2 || teamToNames.size() < 2) return;

        StringBuilder desc = new StringBuilder("Last game of week " + week + " and survivors' picks diverge: ");
        teamToNames.forEach((team, names) ->
            desc.append(String.join("/", names)).append(" on ").append(team).append("; "));
        String key = RaceEvent.EventType.LAST_STAND + ":" + lastGameId;
        EventDraft d = new EventDraft(RaceEvent.EventType.LAST_STAND, lastGameId, desc.toString());
        d.userIds.addAll(userIds);
        drafts.putIfAbsent(key, d);
    }

    /**
     * Fold the pool outcome (services.PoolOutcomeService) into this week's events:
     *
     *  - Decided this week as a SPLIT: every remaining player lost their final pick
     *    this week, so they are co-champions, not casualties. Emit POT_SPLIT and drop
     *    any ELIMINATION not yet announced for them (a eulogy for someone who just
     *    won a share would be wrong). Eliminations announced earlier in the week
     *    stay as they were — they were hedged (below).
     *  - Decided this week as SOLE: emit POOL_WON for the champion.
     *  - Still undecided but a split is possible: an eliminated player is not
     *    finished yet — if everyone still alive also goes down this week, they
     *    share the pot. Say so in the ELIMINATION description.
     */
    private void applyPoolOutcome(int season, int week, Map<String, EventDraft> drafts) {
        model.PoolOutcome outcome = poolOutcomeService.compute(season);

        if (outcome.isDecided() && outcome.getDecidedWeek() == week) {
            if (outcome.isSplit()) {
                drafts.values().removeIf(d -> d.type == RaceEvent.EventType.ELIMINATION);
            }
            RaceEvent ev = poolOutcomeEvent(outcome);
            EventDraft d = new EventDraft(ev.getType(), ev.getGameId(), ev.getDescription());
            d.userIds.addAll(ev.getAffectedUserIds());
            drafts.put(ev.getType() + ":" + ev.getGameId(), d); // last in order: the headline of the tick
            return;
        }

        if (outcome.getType() == model.PoolOutcome.Type.UNDECIDED
                && outcome.getActiveWeek() == week && outcome.isSplitStillPossible()) {
            String stillAlive = model.PoolOutcome.joinNames(outcome.getAlive(), false);
            for (EventDraft d : drafts.values()) {
                if (d.type != RaceEvent.EventType.ELIMINATION) continue;
                d.description.append(" BUT NOT QUITE DEAD: under the pool rules, if every player still alive (")
                             .append(stillAlive)
                             .append(") also loses their final pick this week, everyone who fell this week splits the pot. ")
                             .append("Their only hope now is that the rest go down too.");
            }
        }
    }

    /**
     * The "pool has been won" event for a decided outcome: POOL_WON (sole champion)
     * or POT_SPLIT (co-champions). Null if the pool is not decided. Also used by the
     * scheduler to announce the result outside a game window if the live pass missed it.
     */
    public RaceEvent poolOutcomeEvent(model.PoolOutcome outcome) {
        if (outcome == null || !outcome.isDecided()) return null;
        List<Integer> winnerIds = new ArrayList<>();
        for (model.PoolOutcome.Player p : outcome.getWinners()) winnerIds.add(p.getUserId());
        int week = outcome.getDecidedWeek();

        if (outcome.isSplit()) {
            String desc = "THE POOL IS OVER — POT SPLIT. Every remaining player lost their final pick in Week "
                    + week + ": " + outcome.getWinnerNames() + ". Under the pool rules they are CO-CHAMPIONS and split the "
                    + outcome.getPotDisplay() + " pot equally — " + outcome.getShareDisplay() + " each ("
                    + outcome.getWinners().size() + " players).";
            return new RaceEvent(RaceEvent.EventType.POT_SPLIT, POOL_EVENT_GAME_ID, winnerIds, desc);
        }
        String desc = "THE POOL IS OVER — WE HAVE A CHAMPION. " + outcome.getWinnerNames()
                + " holds the only pick left standing after Week " + week + " and wins the whole "
                + outcome.getPotDisplay() + " pot outright.";
        return new RaceEvent(RaceEvent.EventType.POOL_WON, POOL_EVENT_GAME_ID, winnerIds, desc);
    }

    // ── helpers ─────────────────────────────────────────────────

    /** Did live commentary (drama / trouble / upset alert) already cover this game? Cached per detect(). */
    private boolean dramaPreceded(int season, int week, int gameId, Map<Integer, Boolean> cache) {
        return cache.computeIfAbsent(gameId, id -> commentaryTable.hasEventForGame(season, week, id,
                RaceEvent.EventType.LATE_DRAMA.name(), RaceEvent.EventType.TROUBLE.name(),
                RaceEvent.EventType.UPSET_ALERT.name()));
    }

    private void add(Map<String, EventDraft> drafts, RaceEvent.EventType type, int gameId,
                     int userId, String firstName, String line) {
        String key = type + ":" + gameId;
        EventDraft d = drafts.computeIfAbsent(key, k -> new EventDraft(type, gameId, line));
        if (!d.userIds.contains(userId)) {
            d.userIds.add(userId);
            if (!d.description.toString().equals(line)) {
                d.description.append(" Also affected: ").append(firstName).append(".");
            }
        }
    }

    static boolean isFinal(String status) {
        return "STATUS_FINAL".equals(status) || "Final".equals(status) || "F/OT".equals(status);
    }

    static boolean isLive(String status) {
        return "STATUS_IN_PROGRESS".equals(status) || "STATUS_HALFTIME".equals(status)
                || "STATUS_END_PERIOD".equals(status) || "In Progress".equals(status);
    }

    /** game.period is a numeric string; 0 when null/unparseable. */
    static int parseIntSafe(String s) {
        if (s == null) return 0;
        try { return Integer.parseInt(s.trim()); } catch (NumberFormatException e) { return 0; }
    }

    /** displayClock is "M:SS"; -1 when unknown. */
    static int parseClockSeconds(String clock) {
        if (clock == null || !clock.contains(":")) return -1;
        try {
            String[] parts = clock.trim().split(":");
            return Integer.parseInt(parts[0]) * 60 + Integer.parseInt(parts[1]);
        } catch (Exception e) {
            return -1;
        }
    }

    /** Mutable accumulator while aggregating users per (type, game). */
    private static class EventDraft {
        final RaceEvent.EventType type;
        final int gameId;
        final List<Integer> userIds = new ArrayList<>();
        final StringBuilder description;

        EventDraft(RaceEvent.EventType type, int gameId, String description) {
            this.type = type;
            this.gameId = gameId;
            this.description = new StringBuilder(description);
        }
    }
}
