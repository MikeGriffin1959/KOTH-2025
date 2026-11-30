package model;

import java.io.Serializable;
import java.math.BigDecimal;
import java.math.RoundingMode;
import java.util.ArrayList;
import java.util.List;

/**
 * How the pool stands with respect to being WON (see services.PoolOutcomeService).
 *
 * The two ways to win:
 *   SOLE  — one player has the only pick left standing; they take the whole pot.
 *   SPLIT — every remaining player lost their final pick in the same week; those
 *           players split the pot equally (per player, not per pick).
 *
 * UNDECIDED carries the live picture for the week in progress: who is still
 * alive, and whether a split is still possible (every player still alive could
 * yet be eliminated by a pick that has not gone final).
 */
public class PoolOutcome implements Serializable {
    private static final long serialVersionUID = 1L;

    public enum Type { NONE, UNDECIDED, SOLE, SPLIT }

    /** One pool player, as far as the outcome needs to know them. */
    public static class Player implements Serializable {
        private static final long serialVersionUID = 1L;
        private final int userId;
        private final String username;
        private final String firstName;
        private final String lastName;

        public Player(int userId, String username, String firstName, String lastName) {
            this.userId = userId;
            this.username = username;
            this.firstName = firstName;
            this.lastName = lastName;
        }

        public int getUserId() { return userId; }
        public String getUsername() { return username; }
        public String getFirstName() { return firstName; }
        public String getLastName() { return lastName; }

        /** First name, falling back to the username. */
        public String getShortName() {
            return (firstName == null || firstName.trim().isEmpty()) ? username : firstName.trim();
        }

        /** "First Last", falling back to whatever is present. */
        public String getFullName() {
            String f = firstName == null ? "" : firstName.trim();
            String l = lastName == null ? "" : lastName.trim();
            String full = (f + " " + l).trim();
            return full.isEmpty() ? username : full;
        }
    }

    private Type type = Type.NONE;
    private int decidedWeek;                 // SOLE / SPLIT: the week it was settled
    private int activeWeek;                  // UNDECIDED: the latest week with picks
    private boolean splitStillPossible;      // UNDECIDED: could everyone alive still go out this week?
    private final List<Player> winners = new ArrayList<>();   // SOLE: 1, SPLIT: 2+ (or 1)
    private final List<Player> alive = new ArrayList<>();     // UNDECIDED: players with a pick left
    private BigDecimal pot = BigDecimal.ZERO;

    public boolean isDecided() { return type == Type.SOLE || type == Type.SPLIT; }
    public boolean isSole()  { return type == Type.SOLE; }
    public boolean isSplit() { return type == Type.SPLIT; }

    public Type getType() { return type; }
    public void setType(Type type) { this.type = type; }

    public int getDecidedWeek() { return decidedWeek; }
    public void setDecidedWeek(int decidedWeek) { this.decidedWeek = decidedWeek; }

    public int getActiveWeek() { return activeWeek; }
    public void setActiveWeek(int activeWeek) { this.activeWeek = activeWeek; }

    public boolean isSplitStillPossible() { return splitStillPossible; }
    public void setSplitStillPossible(boolean v) { this.splitStillPossible = v; }

    public List<Player> getWinners() { return winners; }
    public List<Player> getAlive() { return alive; }

    public BigDecimal getPot() { return pot; }
    public void setPot(BigDecimal pot) { this.pot = pot == null ? BigDecimal.ZERO : pot; }

    /** Each winner's share of the pot (the whole pot for a sole winner). */
    public BigDecimal getShare() {
        if (winners.isEmpty()) return BigDecimal.ZERO;
        return pot.divide(BigDecimal.valueOf(winners.size()), 2, RoundingMode.HALF_UP);
    }

    public boolean isWinner(int userId) {
        for (Player p : winners) if (p.getUserId() == userId) return true;
        return false;
    }

    /** "$1,460" for whole dollars, "$486.67" otherwise. */
    public static String money(BigDecimal amount) {
        if (amount == null) return "$0";
        BigDecimal a = amount.setScale(2, RoundingMode.HALF_UP);
        boolean whole = a.stripTrailingZeros().scale() <= 0;
        return "$" + new java.text.DecimalFormat(whole ? "#,##0" : "#,##0.00").format(a);
    }

    public String getPotDisplay()   { return money(pot); }
    public String getShareDisplay() { return money(getShare()); }

    /** "Jana", "Jana and Corey", "Jana, Corey and Joe" — first names. */
    public String getWinnerNames() { return joinNames(winners, false); }

    /** Same, with full names (Home banner). */
    public String getWinnerFullNames() { return joinNames(winners, true); }

    public static String joinNames(List<Player> players, boolean full) {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < players.size(); i++) {
            if (i > 0) sb.append(i == players.size() - 1 ? " and " : ", ");
            sb.append(full ? players.get(i).getFullName() : players.get(i).getShortName());
        }
        return sb.toString();
    }

    @Override
    public String toString() {
        return "PoolOutcome{" + type
                + (isDecided() ? ", week=" + decidedWeek + ", winners=" + getWinnerNames() + ", pot=" + getPotDisplay()
                               : ", activeWeek=" + activeWeek + ", alive=" + alive.size()
                                 + ", splitStillPossible=" + splitStillPossible)
                + "}";
    }
}
