package services;

import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;

import helpers.SqlConnectorCommentaryTable;
import helpers.SqlConnectorPicksPriceTable;
import model.PicksPrice;
import model.PoolOutcome;

/**
 * Decides whether — and how — the pool has been won. The single source of truth
 * for the Home banner, the commentary (events + recap), and the scheduler.
 *
 * POOL RULES (commissioner, Nov 2026). There are two ways to win:
 *   1. SOLE  — a player holds the only pick left standing: every other player is
 *              out and this one cannot be knocked out any more this week (their
 *              picks for the week are all in and enough of them have survived,
 *              or the week is over). They take the whole pot, and the pool is over.
 *   2. SPLIT — every remaining player loses their final pick during the same
 *              week. Those players (everyone who was still alive entering that
 *              week) split the pot equally, per player.
 *
 * The season is replayed week by week from the picks, so the answer never
 * depends on when it is asked: a pool decided in week 13 stays decided in
 * week 13 no matter what anyone picks afterwards.
 */
@Service
public class PoolOutcomeService {

    @Autowired
    private SqlConnectorCommentaryTable commentaryTable;

    @Autowired
    private SqlConnectorPicksPriceTable picksPriceTable;

    /** Current outcome for the season, with the pot filled in. Never throws. */
    public PoolOutcome compute(int season) {
        try {
            List<Map<String, Object>> rows = commentaryTable.getSeasonPickResults(season);
            PoolOutcome outcome = evaluate(rows, commentaryTable.getCompletedWeeks(season));
            outcome.setPot(computePot(season, rows));
            return outcome;
        } catch (Exception e) {
            System.err.println("PoolOutcomeService.compute - error: " + e.getMessage());
            return new PoolOutcome(); // NONE
        }
    }

    // ── pure replay (static so it can be exercised without Spring or a DB) ──

    private static class Tally {
        final PoolOutcome.Player player;
        int remaining;
        int entering;   // lives held coming into the week being replayed
        final Map<Integer, int[]> byWeek = new TreeMap<>(); // week -> {losses, pending, picks}

        Tally(PoolOutcome.Player player, int initial) {
            this.player = player;
            this.remaining = initial;
        }
        int losses(int week)  { int[] v = byWeek.get(week); return v == null ? 0 : v[0]; }
        int pending(int week) { int[] v = byWeek.get(week); return v == null ? 0 : v[1]; }
        int picks(int week)   { int[] v = byWeek.get(week); return v == null ? 0 : v[2]; }

        /**
         * Safe = cannot be eliminated any more this week: every life they brought
         * into the week is already riding on a pick (so no new pick can be added),
         * and fewer of those picks are still unplayed than they have lives left.
         */
        boolean safe(int week) {
            return picks(week) >= entering && pending(week) < remaining;
        }
    }

    /**
     * Rows: one per pick (or one row with a null week for a player with no picks).
     * Keys: idUser, username, firstName, lastName, initialPicks, week (Integer,
     * nullable), isFinal (Boolean), isLoss (Boolean; a tie is a loss).
     * completedWeeks: weeks whose games are all final.
     */
    public static PoolOutcome evaluate(List<Map<String, Object>> rows, java.util.Set<Integer> completedWeeks) {
        PoolOutcome outcome = new PoolOutcome();

        Map<Integer, Tally> tallies = new LinkedHashMap<>();
        int maxWeek = 0;
        for (Map<String, Object> r : rows) {
            int initial = (Integer) r.get("initialPicks");
            if (initial <= 0) continue; // not playing this season
            int userId = (Integer) r.get("idUser");
            Tally t = tallies.get(userId);
            if (t == null) {
                t = new Tally(new PoolOutcome.Player(userId, (String) r.get("username"),
                        (String) r.get("firstName"), (String) r.get("lastName")), initial);
                tallies.put(userId, t);
            }
            Integer week = (Integer) r.get("week");
            if (week == null) continue;
            int[] v = t.byWeek.computeIfAbsent(week, k -> new int[3]);
            v[2]++;
            if (Boolean.TRUE.equals(r.get("isLoss"))) v[0]++;
            else if (!Boolean.TRUE.equals(r.get("isFinal"))) v[1]++;
            maxWeek = Math.max(maxWeek, week);
        }

        if (tallies.size() < 2) return outcome; // NONE — nothing to win against

        List<Tally> stillAlive = new ArrayList<>(tallies.values());
        for (int week = 1; week <= maxWeek; week++) {
            List<Tally> entering = new ArrayList<>();
            for (Tally t : tallies.values()) if (t.remaining > 0) entering.add(t);

            for (Tally t : entering) {
                t.entering = t.remaining;
                t.remaining = Math.max(0, t.remaining - t.losses(week));
            }
            List<Tally> after = new ArrayList<>();
            for (Tally t : entering) if (t.remaining > 0) after.add(t);
            stillAlive = after;

            if (after.isEmpty()) {
                // Rule 2: everyone still in lost their final pick this week. Losses
                // can't be undone, so this is settled the moment the last one falls.
                outcome.setType(PoolOutcome.Type.SPLIT);
                outcome.setDecidedWeek(week);
                for (Tally t : entering) outcome.getWinners().add(t.player);
                return outcome;
            }

            boolean weekComplete = completedWeeks != null && completedWeeks.contains(week);
            if (after.size() == 1) {
                Tally last = after.get(0);
                if (weekComplete || last.safe(week)) {
                    // Rule 1: the only pick left standing, and nothing can take it now.
                    outcome.setType(PoolOutcome.Type.SOLE);
                    outcome.setDecidedWeek(week);
                    outcome.getWinners().add(last.player);
                    return outcome;
                }
                // One player left, but they could still be knocked out this week —
                // which would make it a split with everyone who fell this week.
                return undecided(outcome, week, after, true);
            }
            if (!weekComplete) {
                // Week in progress (or not yet started) with 2+ alive. A split is
                // still possible only while nobody is safe for the week.
                boolean splitPossible = true;
                for (Tally t : after) {
                    if (t.safe(week)) { splitPossible = false; break; }
                }
                return undecided(outcome, week, after, splitPossible);
            }
        }
        return undecided(outcome, maxWeek, stillAlive, false);
    }

    private static PoolOutcome undecided(PoolOutcome outcome, int week, List<Tally> alive, boolean splitPossible) {
        outcome.setType(PoolOutcome.Type.UNDECIDED);
        outcome.setActiveWeek(week);
        outcome.setSplitStillPossible(splitPossible);
        for (Tally t : alive) outcome.getAlive().add(t.player);
        return outcome;
    }

    /** Total pot: every season player's entry cost for the picks they bought (same math as the Home page). */
    private BigDecimal computePot(int season, List<Map<String, Object>> rows) {
        List<PicksPrice> prices = picksPriceTable.getPickPrices(season);
        if (prices.isEmpty()) return BigDecimal.ZERO;
        PicksPrice p = prices.get(0);
        BigDecimal[] tier = { p.getPickPrice1(), p.getPickPrice2(), p.getPickPrice3(),
                              p.getPickPrice4(), p.getPickPrice5() };

        Map<Integer, Integer> initialByUser = new LinkedHashMap<>();
        for (Map<String, Object> r : rows) {
            initialByUser.put((Integer) r.get("idUser"), (Integer) r.get("initialPicks"));
        }
        BigDecimal pot = BigDecimal.ZERO;
        for (int initial : initialByUser.values()) {
            int picks = Math.min(Math.min(initial, p.getMaxPicks()), tier.length);
            for (int i = 0; i < picks; i++) {
                if (tier[i] != null) pot = pot.add(tier[i]);
            }
        }
        return pot;
    }
}
