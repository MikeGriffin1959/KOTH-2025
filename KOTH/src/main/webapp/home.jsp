<%@ page language="java" contentType="text/html; charset=UTF-8" pageEncoding="UTF-8"%>
<%@ page import="java.util.*, java.time.LocalDateTime, java.time.format.DateTimeFormatter" %>
<%@ page errorPage="error.jsp" %>
<%
System.out.println("home.jsp: Starting home.jsp");

// Retrieve attributes set by HomeServlet
String currentSeason = (String) request.getAttribute("currentSeason");
String currentWeekStr = (String) request.getAttribute("currentWeek");

System.out.println("home.jsp: Retrieved attributes - Season: " + currentSeason +
        ", Week: " + currentWeekStr);

if (currentSeason == null) currentSeason = String.valueOf(java.time.Year.now().getValue());
if (currentWeekStr == null) currentWeekStr = "1";
int currentWeek = Integer.parseInt(currentWeekStr);

//Initialize playoff round names
Map<Integer, String> playoffRoundNames = new HashMap<>();
playoffRoundNames.put(19, "W");
playoffRoundNames.put(20, "DV"); 
playoffRoundNames.put(21, "CC");
playoffRoundNames.put(22, "SB");

//Use 1 as the start week for regular season
int startWeek = 1;
int endWeek = currentWeek > 18 ? 22 : currentWeek;

System.out.println("home.jsp: Using values - Season: " + currentSeason + 
        ", StartWeek: " + startWeek + ", EndWeek: " + endWeek);

//Determine week labels
String[] weekLabels = new String[endWeek - startWeek + 1];
for (int i = startWeek; i <= endWeek; i++) {
	weekLabels[i - startWeek] = i > 18 ? playoffRoundNames.get(i) : String.valueOf(i);
}

Boolean userHasPaid = (Boolean) request.getAttribute("userHasPaid");

// Retrieve other data attributes
Map<Integer, Map<String, List<Map<String, Object>>>> optimizedData =
    (Map<Integer, Map<String, List<Map<String, Object>>>>) request.getAttribute("optimizedData");
if (optimizedData == null) optimizedData = new HashMap<>();

Map<String, Integer> initialPicks = (Map<String, Integer>) request.getAttribute("initialPicks");
if (initialPicks == null) initialPicks = new HashMap<>();

Map<String, Integer> userLosses = (Map<String, Integer>) request.getAttribute("userLosses");
if (userLosses == null) userLosses = new HashMap<>();

Map<String, String> teamNameToAbbrev = (Map<String, String>) request.getAttribute("teamNameToAbbrev");
if (teamNameToAbbrev == null) teamNameToAbbrev = new HashMap<>();

List<String> allUsers = (List<String>) request.getAttribute("allUsers");
if (allUsers == null) allUsers = new ArrayList<>();

Map<String, String> userFullNames = (Map<String, String>) request.getAttribute("userFullNames");
if (userFullNames == null) userFullNames = new HashMap<>();

Map<String, Boolean> teamResults = (Map<String, Boolean>) request.getAttribute("teamResults");
if (teamResults == null) teamResults = new HashMap<>();

// ✅ Mask Picks attributes
Boolean maskPicks = (Boolean) request.getAttribute("maskPicks");
if (maskPicks == null) maskPicks = false;
// Games that have kicked off (by ESPN status OR by kickoff time) — picks for these are never masked
java.util.Set<String> revealedTeams = (java.util.Set<String>) request.getAttribute("revealedTeams");
if (revealedTeams == null) revealedTeams = new java.util.HashSet<>();
java.util.Set<String> revealedGameIds = (java.util.Set<String>) request.getAttribute("revealedGameIds");
if (revealedGameIds == null) revealedGameIds = new java.util.HashSet<>();
Map<String, Long> teamKickoff = (Map<String, Long>) request.getAttribute("teamKickoff");
if (teamKickoff == null) teamKickoff = new HashMap<>();
Map<String, String> teamScoreLine = (Map<String, String>) request.getAttribute("teamScoreLine");
if (teamScoreLine == null) teamScoreLine = new HashMap<>();
Map<String, Boolean> teamAhead = (Map<String, Boolean>) request.getAttribute("teamAhead");
if (teamAhead == null) teamAhead = new HashMap<>();
Map<String, String> teamScoreStatus = (Map<String, String>) request.getAttribute("teamScoreStatus");
if (teamScoreStatus == null) teamScoreStatus = new HashMap<>();
String currentUserName = (String) request.getAttribute("currentUserName");

%>

<%!
private List<String> sortUsersByRemainingPicks(List<String> users, Map<String, Integer> initialPicks,
                                               Map<String, Integer> userLosses, String currentUser) {
    return users.stream()
        .sorted((u1, u2) -> {
            // The logged-in player always sits at the top; everything else keeps the existing order.
            boolean me1 = u1.equals(currentUser);
            boolean me2 = u2.equals(currentUser);
            if (me1 != me2) return me1 ? -1 : 1;

            int remainingPicks1 = getRemainingPicks(u1, initialPicks, userLosses);
            int remainingPicks2 = getRemainingPicks(u2, initialPicks, userLosses);
            
            if (remainingPicks1 > 0 && remainingPicks2 > 0) {
                return u1.toLowerCase().compareTo(u2.toLowerCase());
            } else if (remainingPicks1 > 0) {
                return -1;
            } else if (remainingPicks2 > 0) {
                return 1;
            } else {
                return u1.toLowerCase().compareTo(u2.toLowerCase());
            }
        })
        .collect(java.util.stream.Collectors.toList());
}

private int getRemainingPicks(String user, Map<String, Integer> initialPicks, Map<String, Integer> userLosses) {
    int initial = initialPicks.getOrDefault(user, 0);
    int losses = userLosses.getOrDefault(user, 0);
    return Math.max(0, initial - losses);
}
%>

<!DOCTYPE html>
<html>
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1, shrink-to-fit=no">
    <title>KOTH</title>
    <link rel="icon" type="image/png" href="KOTH-Tab-Icon.png">
    <link rel="manifest" href="manifest.webmanifest">
    <meta name="theme-color" content="#1A43BF">
    <link rel="apple-touch-icon" href="icon-180.png">
    <meta name="apple-mobile-web-app-capable" content="yes">
    <meta name="apple-mobile-web-app-status-bar-style" content="black">
    <script>if ('serviceWorker' in navigator) { window.addEventListener('load', function () { navigator.serviceWorker.register('sw.js'); }); }</script>
    <link rel="stylesheet" href="https://stackpath.bootstrapcdn.com/bootstrap/4.5.2/css/bootstrap.min.css">
    <link rel="stylesheet" type="text/css" href="styles.css">
    <style>
	 /* Base table styles */
	.table-custom {
	    table-layout: fixed;
	    width: auto;
	    margin-bottom: 0;
	}
	
	.table-custom thead th,
	.table-custom th.player-column {
	    background-color: #1A43BF;
	    color: white;
	    font-weight: bold;
	}
	
	.table-container {
	    max-height: none;
	    overflow-y: visible;
	    position: relative;
	}
	
	.table-responsive {
	    overflow-x: auto;
	    -webkit-overflow-scrolling: touch;
	}
	
	/* Player column styles */
	.player-column {
	    width: 80px;
	    min-width: 120px;
	    max-width: 30px;
	    padding: 3px 5px;
	    text-align: left;
	    cursor: pointer;
	    overflow: hidden;
	    white-space: nowrap;
	    position: sticky;
	    left: 0;
	    z-index: 2;
	    background-color: #1A43BF;
	}
	
	tbody .player-column {
	    background-color: black;
	}
	
	.player-column::after {
	    content: '';
	    position: absolute;
	    top: 0;
	    right: 0;
	    bottom: 0;
	    width: 4px;
	    background: linear-gradient(to right, rgba(0,0,0,0.1), rgba(0,0,0,0));
	    pointer-events: none;
	}
	
	.player-column span {
	    font-size: 0.9em;
	    white-space: nowrap;
	    overflow: hidden;
	    text-overflow: ellipsis;
	    display: block;
	}
	
	/* Week column styles */
	.week-column {
	    width: 35px;
	    min-width: 35px;
	    max-width: 35px;
	    padding: 5px;
	    text-align: center;
	    white-space: nowrap;
	    overflow: hidden;
	    text-overflow: ellipsis;
	}
	
	.week-column.playoff {
        background-color: #2A1B3D;
        color: gold;
        font-weight: bold;
    }

    .week-column.playoff .team-logo {
        border-width: 2px !important;
    }
	
	td.week-column .team-logo {
	    width: 30px;
	    height: 30px;
		margin: 1px auto; 
    	display: block; 
	}
	
	/* Dynamic height for logo containers - per user basis */
	td.week-column .logo-container {
	    display: grid;
	    align-items: center;
	    justify-items: center;
	    row-gap: 2px;
	    transform: none;
	    /* Grid rows will be set dynamically per user */
	}
	
	/* Pick circles styles */
	.pick-circles {
	    display: flex;
	    justify-content: flex-start;
	    margin-bottom: 5px;
	}
	
	.pick-circle {
	    width: 20px;
	    height: 20px;
	    border-radius: 50%;
	    margin: 0 2px;
	    border: 1px solid black;
	}
	
	.pick-circle.active {
	    background-color: green;
	}
	
	.pick-circle.inactive {
	    background-color: red;
	}
	
	/* Champion banner — shown once the pool has been won */
	.champion-banner {
	    background: linear-gradient(135deg, #3a2c00 0%, #1a1400 100%);
	    border: 1px solid #d4af37;
	    border-radius: 6px;
	    box-shadow: 0 0 12px rgba(212, 175, 55, 0.5);
	    color: #fff;
	    margin: 10px 10px 0 15px;
	    max-width: 560px;
	    padding: 12px 16px;
	}
	.champion-title {
	    color: #d4af37;
	    font-size: 0.85rem;
	    font-weight: 700;
	    letter-spacing: 0.5px;
	    text-transform: uppercase;
	}
	.champion-title i { margin-right: 6px; }
	.champion-names { font-size: 1.35rem; font-weight: 700; line-height: 1.25; margin: 4px 0; }
	.champion-detail { color: #e6dcc0; font-size: 0.9rem; }
	.champion-detail strong { color: #fff; }

	/* Info box styles */
	.info-box-wrapper {
	    display: flex;
	    justify-content: flex-start;
	    width: 100%;
	    margin-bottom: 20px;
	    padding-left: 0;
	    padding-right: 10px;
	}
	
	.info-box {
	    background-color: black;
	    border-radius: 5px;
	    padding: 10px;
	    box-shadow: 0 0 10px rgba(255, 255, 255, 0.3);
	    display: inline-block;
	    min-width: 100px;
	    margin-left: 15px;
	    margin-top: 10px;
	}
	
	.info-box p {
	    color: white;
	    font-weight: bold;
	    margin-bottom: 10px;
	    white-space: nowrap;
	}
	
	.info-box strong {
	    color: light gray;
	    margin-right: 5px;
	}
	
	/* Teams card styles */
	.teams-card {
	    background-color: black;
	    border: 1px solid white;
	    box-shadow: 0 0 10px rgba(255, 255, 255, 0.3);
	    margin: 0 0 0 20px;
	    min-width: 200px;
	    position: relative;
	    overflow: hidden;
	}
	
	.teams-card .card-header {
	    background-color: #1A43BF;
	    color: white;
	    text-align: center;
	    padding: 10px;
	    font-weight: bold;
	    width: 100%;
	}
	
	.teams-card-body {
	    padding: 8px;
	    background-color: black;
	}
	
	/* Teams container and items */
	.teams-container {
	    display: grid;
	    grid-template-columns: repeat(3, minmax(0, 1fr));
	    gap: 6px;
	    width: 100%;
	    padding: 0;
	    justify-content: center;
	    background-color: black;
	}
	
	.team-item {
	    display: flex;
	    flex-direction: column;
	    align-items: center;
	    justify-content: center;
	    width: 100%;
	}
	
	/* Logo styles */
	.team-logo {
	    background-size: contain;
	    background-position: center;
	    background-repeat: no-repeat;
	    border-style: solid;
	    border-width: 1px !important;
	    border-radius: 0 !important;
	}
	
	.team-item .logo-container {
	    width: 55px;
	    height: 55px;
	    display: flex;
	    align-items: center;
	    justify-content: center;
	    margin: 0 auto;
	}
	
	.team-item .team-logo {
	    width: 50px;
	    height: 50px;
	    margin: 0 auto;
	}
	
	.team-item span {
	    font-size: 0.8em;
	    margin-top: 4px;
	    display: block;
	    width: 100%;
	    text-align: center;
	}
	
	/* Live/final score under the pick count: green = this team ahead, red = tied or behind */
	.team-item span.score-line {
	    font-size: 0.72em;
	    font-weight: 700;
	    margin-top: 0;
	    line-height: 1.1;
	}
	.team-item span.score-ahead  { color: #4caf50; }
	.team-item span.score-behind { color: #ff5252; }
	.team-item span.score-status {
	    font-size: 0.62em;
	    color: #b8c0d0;
	    margin-top: 0;
	    line-height: 1.1;
	    white-space: nowrap;
	}

	/* Status styles (keep .pick-win grouped with .winner — a 9/20 edit split them
	   and the player grid lost its green win outlines) */
	.pick-win,
	.winner .team-logo {
	    border-color: green !important;
	}
	
	.pick-loss,
	.loser .team-logo {
	    border-color: red !important;
	}
	
	.pick-pending {
	    border-color: transparent !important;
	}
	
	/* Message styles */
	.deadbeat-message,
	.unpaid-message {
	    color: red;
	    font-weight: bold;
	    text-align: center;
	    margin-top: 20px;
	    font-size: 24px;
	}
	
	.deadbeat-message {
	    animation: blink 1s linear infinite;
	}
	
	@keyframes blink {
	    0% { opacity: 1; }
	    50% { opacity: 0; }
	    100% { opacity: 1; }
	}
	
	/* Responsive breakpoints */
	@media (min-width: 1200px) {
	    .teams-card {
	        width: 280px;
	    }
	}
	
	@media (min-width: 992px) and (max-width: 1199px) {
	    .teams-card {
	        width: 260px;
	        margin-left: 15px;
	    }
	}
	
	@media (min-width: 768px) and (max-width: 991px) {
	    .teams-card {
	        width: 240px;
	        margin-left: 15px;
	    }
	    
	    .teams-card-body {
	        padding: 6px;
	    }
	    
	    .teams-container {
	        gap: 4px;
	    }
	    
	    .team-item .logo-container {
	        width: 52px;
	        height: 52px;
	    }
	    
	    .team-item .team-logo {
	        width: 48px;
	        height: 48px;
	    }
	    
	    .team-item span {
	        font-size: 0.75em;
	        margin-top: 2px;
	    }
	}
	
	@media (min-width: 576px) and (max-width: 767px) {
	    .teams-card {
	        width: 220px;
	        margin-left: 10px;
	    }
	    
	    .team-item .logo-container {
	        width: 50px;
	        height: 50px;
	    }
	    
	    .team-item .team-logo {
	        width: 45px;
	        height: 45px;
	    }
	}
	
	@media (max-width: 575px) {
	    .teams-card {
	        width: 200px;
	        margin-left: 5px;
	    }
	    
	    .teams-container {
	        gap: 4px;
	        padding: 6px;
	    }
	    
	    .team-item .logo-container {
	        width: 45px;
	        height: 45px;
	    }
	    
	    .team-item .team-logo {
	        width: 40px;
	        height: 40px;
	    }
	}
	@media (max-width: 768px) {
    /* Container padding adjustment */
    .container {
        padding-left: 0px;  /* Reduced from 20px */
        padding-right: 0px; /* Reduced from 20px */
        max-width: 100%;
    }

    /* Info box wrapper adjustment */
    .info-box-wrapper {
        padding-left: 0px;
        padding-right: 0px;
    }

    /* Teams card adjustment */
    .teams-card {
        margin-left: 0px;
    }

    /* Table responsiveness adjustment */
    .table-responsive {
        padding-left: 0;
        padding-right: 0;
    }

    .table-container {
        margin-left: -50px;
        margin-right:-25px;
    }

    .info-box-wrapper {
        padding-left: 5px;
        padding-right: 5px;
        margin-bottom: 10px;  /* Reduced from 20px */
    }

    /* Info box size and spacing adjustments */
    .info-box {
        margin-left: 5px;
        padding: 6px 8px;     /* Reduced padding */
        min-width: 80px;      /* Reduced from 100px */
        margin-top: 5px;      /* Reduced from 10px */
    }

    /* Info box text adjustments */
    .info-box p {
        font-size: 0.85rem;   /* Reduced from default */
        margin-bottom: 5px;   /* Reduced from 10px */
    }

    .info-box strong {
        font-size: 0.85rem;   /* Reduced from default */
        margin-right: 3px;    /* Reduced from 5px */
    }

    /* Container padding adjustment (keeping from previous update) */
	/* Adjust the column containing the teams card */
    .col-md-4 {
        margin-left: -5px;  /* Move the entire column left */
    }
}
    
/* invisible placeholder that still takes space */
.logo-spacer {
    visibility: hidden;      /* keeps the space, hides content */
    border: none !important; /* no border outline */
}

.team-item.winner .team-logo {
    border-color: green !important;
}

.team-item.loser .team-logo {
    border-color: red !important;
}
	</style>
    <script>
        function goToMakePicks(username) {
            window.location.href = 'MakePicksServlet?username=' + encodeURIComponent(username);
        }
    </script>
</head>

<body>
  <div class="container">
       <!-- Header Section -->
       <jsp:include page="header.jsp">
           <jsp:param name="pageTitle" value="Home" />
       </jsp:include>
       
       <%-- Pool won: sole champion (only pick left standing) or split pot (every
            remaining player lost their final pick the same week). --%>
       <%
       model.PoolOutcome poolOutcome = (model.PoolOutcome) request.getAttribute("poolOutcome");
       if (poolOutcome != null && poolOutcome.isDecided()) {
       %>
       <div class="champion-banner">
           <div class="champion-title"><i class="fas fa-trophy"></i>
               <%= poolOutcome.isSole() ? "KOTH " + currentSeason + " Champion" : "KOTH " + currentSeason + " &mdash; Pot Split" %>
           </div>
           <% if (poolOutcome.isSole()) { %>
               <div class="champion-names"><%= org.springframework.web.util.HtmlUtils.htmlEscape(poolOutcome.getWinnerFullNames()) %></div>
               <div class="champion-detail">Held the only pick left standing after Week <%= poolOutcome.getDecidedWeek() %>
                   and wins the <strong><%= poolOutcome.getPotDisplay() %></strong> pot.</div>
           <% } else { %>
               <div class="champion-names"><%= org.springframework.web.util.HtmlUtils.htmlEscape(poolOutcome.getWinnerFullNames()) %></div>
               <div class="champion-detail">Every remaining player lost their final pick in Week <%= poolOutcome.getDecidedWeek() %>,
                   so they split the <strong><%= poolOutcome.getPotDisplay() %></strong> pot equally:
                   <strong><%= poolOutcome.getShareDisplay() %></strong> each.</div>
           <% } %>
       </div>
       <% } %>

       <!-- Info Box Section -->
       <div class="info-box-wrapper">
           <div class="info-box">
               <p><strong>Total Pot:</strong> $${sessionScope.totalPot}</p>
               <p><strong>Players Left:</strong> ${sessionScope.usersWithRemainingPicks}/${sessionScope.totalPlayers}</p>
               <p><strong>Total Picks Left:</strong> ${sessionScope.totalRemainingPicks}/${sessionScope.totalInitialPicks}</p>
               <p><strong>Your Picks Left:</strong> ${sessionScope.userRemainingPicks[sessionScope.userName]}</p>
           </div>
       </div>
                 
       <!-- AI Commentary teaser -->
       <jsp:include page="commentaryBlurb.jsp" />

       <!-- This Week's Picks Section -->
       <div class="col-md-4">
           <div class="teams-card card">
               <div class="card-header">
                   <h5 class="mb-0">This Week's Picks</h5>
               </div>
               <div class="card-body teams-card-body">
                   <div class="teams-container">
                       <%
                       Map<String, Integer> teamPickCounts = (Map<String, Integer>) request.getAttribute("teamPickCounts");

                       if (teamPickCounts != null && !teamPickCounts.isEmpty()) {
                           List<Map.Entry<String, Integer>> sortedTeams = new ArrayList<>(teamPickCounts.entrySet());
                           // Tile order: revealed teams first (most picks first), then masked teams by
                           // kickoff time (next to unmask on top), alphabetical tiebreak. Masked tiles are
                           // deliberately NOT ordered by pick count — that would leak hidden popularity.
                           final boolean maskOn = maskPicks;
                           final Map<String, Boolean> resultsRef = teamResults;
                           final java.util.Set<String> revealedRef = revealedTeams;
                           final Map<String, Long> kickoffRef = teamKickoff;
                           final Map<String, String> abbrRef = teamNameToAbbrev;
                           Collections.sort(sortedTeams, (a, b) -> {
                               String aa = abbrRef.getOrDefault(a.getKey(), a.getKey());
                               String ab = abbrRef.getOrDefault(b.getKey(), b.getKey());
                               boolean ra = !maskOn || revealedRef.contains(aa) || resultsRef.containsKey(aa);
                               boolean rb = !maskOn || revealedRef.contains(ab) || resultsRef.containsKey(ab);
                               if (ra != rb) return ra ? -1 : 1;
                               if (ra) {
                                   int c = b.getValue().compareTo(a.getValue());
                                   return c != 0 ? c : aa.compareTo(ab);
                               }
                               long ka = kickoffRef.getOrDefault(aa, Long.MAX_VALUE);
                               long kb = kickoffRef.getOrDefault(ab, Long.MAX_VALUE);
                               return ka != kb ? Long.compare(ka, kb) : aa.compareTo(ab);
                           });

                           for (Map.Entry<String, Integer> entry : sortedTeams) {
                               String teamName = entry.getKey();
                               Integer count = entry.getValue();
                               String teamAbbr = teamNameToAbbrev.get(teamName);
                               if (teamAbbr == null) {
                                   teamAbbr = teamName;
                               }
                               
                               String resultClass = "";
                               boolean gameRevealed = false;
                               if (teamResults != null && teamResults.containsKey(teamAbbr)) {
                                   resultClass = teamResults.get(teamAbbr) ? "winner" : "loser";
                                   gameRevealed = true;
                               }
                               if (revealedTeams.contains(teamAbbr)) {
                                   gameRevealed = true;   // kicked off (in progress or final)
                               }
                               
                               // ✅ Mask Picks: show NFL shield for teams whose game hasn't kicked off
                               boolean maskedTeam = maskPicks && !gameRevealed;
                               // All masked picks collapse into ONE shield tile: one tile per hidden
                               // team would reveal how many distinct teams were picked. Revealed
                               // teams sort first, so the first masked entry is also the last tile.
                               if (maskedTeam) {
                       %>
                               <div class="team-item">
                                   <div class="logo-container">
                                       <div class="team-logo"
                                            style="background-image: url('images/team-Logos/nfl-logo.svg');"
                                            title="Picks (masked until kickoff)">
                                       </div>
                                   </div>
                                   <span>?</span>
                               </div>
                       <%
                                   break;
                               }
                               String displayLogo = "images/team-Logos/" + teamAbbr.toLowerCase() + "-logo.svg";
                               String displayTitle = teamName;
                       %>
                               <div class="team-item <%= resultClass %>">
                                   <div class="logo-container">
                                       <div class="team-logo" 
                                            style="background-image: url('<%= displayLogo %>');"
                                            title="<%= displayTitle %>">
                                       </div>
                                   </div>
                                   <span><%= count %></span>
                                   <%
                                       String scoreLine = teamScoreLine.get(teamAbbr);
                                       if (scoreLine != null) {
                                           boolean ahead = Boolean.TRUE.equals(teamAhead.get(teamAbbr));
                                   %>
                                   <span class="score-line <%= ahead ? "score-ahead" : "score-behind" %>"><%= scoreLine %></span>
                                   <%
                                           String scoreStatus = teamScoreStatus.get(teamAbbr);
                                           if (scoreStatus != null) {
                                   %>
                                   <span class="score-status"><%= scoreStatus %></span>
                                   <%
                                           }
                                       }
                                   %>
                               </div>
                       <%
                           }
                       } else {
                           out.println("<div></div>");
                       }
                       %>
                   </div>
               </div>
           </div>
       </div>
       
       <% if (userHasPaid != null && !userHasPaid) { %>
           <h1 class="deadbeat-message">Player has not paid</h1>
       <% } %>
       <% if (userHasPaid != null && !userHasPaid && "Dawg Days".equals(session.getAttribute("userName"))) { %>
           <h1 class="deadbeat-message">Pay your KOTH fee, you deadbeat!</h1>
       <% } %>
       
       <!-- Player's Picks Section -->
       <div class="table-container">
           <div class="table-responsive">
               <table class="table table-bordered table-custom">
                   <thead>
                       <tr>
                           <th class="player-column">Player</th>
                           <% for (String weekLabel : weekLabels) { %>
                               <th class="week-column"><%= weekLabel %></th>
                           <% } %>
                       </tr>
                   </thead>
                   <tbody>
						<% 
						if (allUsers != null && !allUsers.isEmpty()) {
						   allUsers = sortUsersByRemainingPicks(allUsers, initialPicks, userLosses, currentUserName);
						   
						   for (String user : allUsers) { 
						       Integer userInitialPicksObj = initialPicks.get(user);
						       Integer userLossCountObj = userLosses.get(user);
						       
						       int userInitialPicks = (userInitialPicksObj != null) ? userInitialPicksObj : 0;
						       int userLossCount = (userLossCountObj != null) ? userLossCountObj : 0;
						       
						       int activePicks = Math.max(0, userInitialPicks - userLossCount);
						       
						       String fullName = userFullNames.get(user);
						       if (fullName == null) {
						           fullName = user;
						       }
						%>
						       <tr>
						           <th class="player-column" onclick="goToMakePicks('<%= user %>')">
						               <div class="pick-circles">
						                   <% for (int i = 1; i <= userInitialPicks; i++) { 
						                       boolean isActive = i <= activePicks;
						                   %>
						                       <div class="pick-circle <%= isActive ? "active" : "inactive" %>"></div>
						                   <% } %>
						               </div>
						               <span class="player-name" title="<%= fullName %>"><%= user %></span>
						           </th>
						           <%
						           for (int weekNumber = startWeek; weekNumber <= endWeek; weekNumber++) {
						               boolean weekDataExists = optimizedData != null && optimizedData.containsKey(weekNumber);
						            // Calculate this user's row height (minimum 2)
						               int userRowHeight = Math.max(2, userInitialPicks);
						               if (userInitialPicks <= 2) {
						                   System.out.println("DEBUG: User=" + user + ", userInitialPicks=" + userInitialPicks + ", userRowHeight=" + userRowHeight + ", week=" + weekNumber);
						               }
						           %>
						               <td class="week-column">
    										<div class="logo-container" style="grid-template-rows: repeat(<%= userRowHeight %>, 1fr);">
										    <% 
										    if (weekDataExists) {
										        List<Map<String, Object>> userPicks = new ArrayList<>();
										        Map<String, List<Map<String, Object>>> weekData = optimizedData.get(weekNumber);
										        
										        // Collect all picks for this user in this week
										        for (List<Map<String, Object>> gamePicks : weekData.values()) {
										            for (Map<String, Object> pick : gamePicks) {
										                if (user.equals(pick.get("username")) && pick.get("selectedTeam") != null) {
										                    String status = (String) pick.get("status");
										                    String pickResult = "pick-pending";
										                    
										                    if ("STATUS_FINAL".equals(status)) {
										                        int homeScore = (int) pick.get("homeScore");
										                        int awayScore = (int) pick.get("awayScore");
										                        String selectedTeam = (String) pick.get("selectedTeam");
										                        String homeTeamName = (String) pick.get("homeTeamName");
										
										                        String selectedTeamAbbr = teamNameToAbbrev.get(selectedTeam);
										                        String homeTeamAbbr = teamNameToAbbrev.get(homeTeamName);
										                        boolean isHomeTeam = selectedTeamAbbr.equals(homeTeamAbbr);
										                        boolean isWin = (homeScore > awayScore && isHomeTeam) || 
										                                       (awayScore > homeScore && !isHomeTeam);
										                        pickResult = isWin ? "pick-win" : "pick-loss";
										                    }
										                    pick.put("result", pickResult);
										                    userPicks.add(pick);
										                }
										            }
										        }
										
										        // Modified sort to put losses first, then pending, then wins
										        Collections.sort(userPicks, new Comparator<Map<String, Object>>() {
										            @Override
										            public int compare(Map<String, Object> p1, Map<String, Object> p2) {
										                String result1 = (String) p1.get("result");
										                String result2 = (String) p2.get("result");
										                
										                // Loss = 2, pending = 1, win = 0
										                int sort1 = "pick-loss".equals(result1) ? 2 : ("pick-pending".equals(result1) ? 1 : 0);
										                int sort2 = "pick-loss".equals(result2) ? 2 : ("pick-pending".equals(result2) ? 1 : 0);
										                
										                return sort2 - sort1;
										            }
										        });
										
										        int showCount = userPicks.size();

												// Add spacers at the TOP to fill remaining slots
												for (int i = showCount; i < userRowHeight; i++) {
												%>
												    <div class="team-logo logo-spacer" style="visibility: hidden !important; width: 30px !important; height: 30px !important; margin: 1px auto !important; border: none !important;"></div>
												<%
												}
												
												// Then display the actual picks at the bottom
												for (int i = 0; i < showCount; i++) {
												    Map<String, Object> pick = userPicks.get(i);
												    String teamAbbr = teamNameToAbbrev.get(pick.get("selectedTeam"));
												    String pickResult = (String) pick.get("result");
												    String pickStatus = (String) pick.get("status");
												    
												    // ✅ Mask Picks: mask other users' picks for games that haven't kicked off
												    // (kickoff time counts, not just ESPN status — see HomeServlet.revealedGameIds)
												    boolean maskThisPick = maskPicks
												        && "STATUS_SCHEDULED".equals(pickStatus)
												        && !revealedGameIds.contains(String.valueOf(pick.get("gameId")))
												        && !user.equals(currentUserName);
												    
												    String gridLogo = maskThisPick
												        ? "images/team-Logos/nfl-logo.svg"
												        : "images/team-Logos/" + teamAbbr.toLowerCase() + "-logo.svg";
												    String gridTitle = maskThisPick ? "Pick (masked)" : (String) pick.get("selectedTeam");
												    String gridResult = maskThisPick ? "pick-pending" : pickResult;
												%>
												    <div class="team-logo <%= gridResult %>" 
												         style="background-image: url('<%= gridLogo %>')"
												         title="<%= gridTitle %>">
												    </div>
												<%
												}
										
										    } else {
										    %>
										        <div style="grid-row: 1 / -1; display: flex; align-items: center; justify-content: center;">
										            <span>-</span>
										        </div>
										    <%
										    }
										    %>
										    </div>
										</td>
						           <%
						           }
						           %>
						       </tr>
						<% 
						   }
						}
						%>
						</tbody>
               </table>
           </div>
       </div>
   </div>

   <script>
        function goToMakePicks(username) {
            window.location.href = 'MakePicksServlet?username=' + encodeURIComponent(username);
        }
        
        function truncateUsernames() {
            const playerColumns = document.querySelectorAll('.player-column');
            playerColumns.forEach(column => {
                const span = column.querySelector('.player-name');
                if (!span) return;
                
                const username = span.textContent;
                if (!username) return;
                
                span.textContent = username;
                
                requestAnimationFrame(() => {
                    if (!column.offsetWidth) return;
                    const maxWidth = column.offsetWidth - 20;
                    
                    if (span.offsetWidth > maxWidth) {
                        let text = username;
                        while (span.offsetWidth > maxWidth && text.length > 12) {
                            text = text.slice(0, -1);
                            span.textContent = text + '...';
                        }
                    }
                });
            });
        }
        
     	// Simple page refresh every 5 minutes
        setInterval(function() { location.reload(); }, 300000);

        let resizeTimer;
        window.addEventListener('load', () => {
            setTimeout(truncateUsernames, 100);
        });

        window.addEventListener('resize', () => {
            clearTimeout(resizeTimer);
            resizeTimer = setTimeout(truncateUsernames, 100);
        });
    </script>
</body>
<%@ include file="footer.jsp" %>
</html>
