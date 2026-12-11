#!/usr/bin/env bash
# Werkt de feed één keer bij en stopt dan (LOOPTIJD_MINUTEN 0).
#
# Tot december 2026 liep elke run 5,5 uur door en haalde hij elk kwartier op.
# GitHub blokkeerde op 23 nov 2026 het NOS-project, dat net zo draaide, wegens
# de gebruiksvoorwaarden: Actions is niet bedoeld om de hele dag een robot te
# laten draaien. Nu duurt een run een halve minuut, zoals bij NRC en FD. De
# nieuwsfeed van Tweakers bevat zelf twee dagen aan artikelen, dus ook met
# uren tussen de runs gaat er niets verloren; alleen het dagbestand komt soms
# later dan 17:00.
#
# Er wordt alleen gecommit als de artikelen veranderen (nieuw artikel, andere
# tekst, dagbestand), niet als alleen lastBuildDate verschuift. Aan het eind
# wordt nog gepusht wat eerder niet weg kon.
set -u

LOOPTIJD_MINUTEN="${LOOPTIJD_MINUTEN:-0}"
INTERVAL_MINUTEN="${INTERVAL_MINUTEN:-15}"
BESTANDEN="docs/feed.xml archive.json dagen/"

# Wat de lezer ziet: de feed zonder bouwtijd, plus de dagbestanden.
inhoud() {
  grep -v '<lastBuildDate>' docs/feed.xml 2>/dev/null
  cat dagen/* 2>/dev/null
}

klaarzetten() {
  git add $BESTANDEN
  if ! git diff --staged --quiet; then
    git commit -q -m "Feed bijgewerkt ($(date -u +'%Y-%m-%d %H:%M UTC'))"
  fi
}

commit_en_push() {
  klaarzetten
  # Ook een eerder mislukte push wordt hier alsnog geprobeerd.
  for poging in 1 2 3; do
    if ! git fetch -q origin main; then
      sleep 10
      continue
    fi
    if ! git rebase -q origin/main; then
      # Botsing in de bestanden van de robot: er staat iets nieuwers op GitHub
      # dan waar deze run op begon. Opnieuw rebasen botst dan elke keer weer, en
      # de run kon 5,5 uur lang niets kwijt (13 okt 2026). Dus: de nieuwste
      # versie nemen en daarop opnieuw ophalen. Wat alleen deze run sinds zijn
      # laatste push zag en nu niet meer te zien is, gaat daarbij verloren.
      echo "Botsing met GitHub; opnieuw ophalen op de nieuwste versie." >&2
      git rebase --abort 2>/dev/null
      git reset -q --hard origin/main
      python3 tweakers_feed.py || echo "Ophalen mislukt; volgende keer opnieuw." >&2
      klaarzetten
    fi
    if [ "$(git rev-list --count origin/main..HEAD)" = 0 ]; then
      return 0
    fi
    if git push -q origin HEAD:main; then
      echo "Gepusht."
      return 0
    fi
    sleep 10
  done
  echo "Pushen mislukt; volgende keer opnieuw." >&2
}

einde=$(( $(date +%s) + LOOPTIJD_MINUTEN * 60 ))
vorige=$(mktemp)
inhoud > "$vorige"
while :; do
  echo "=== $(date -u +'%H:%M UTC')"
  python3 tweakers_feed.py || echo "Ophalen mislukt; volgende keer opnieuw." >&2
  nu=$(mktemp)
  inhoud > "$nu"
  if cmp -s "$vorige" "$nu"; then
    rm "$nu"
    echo "Geen veranderingen in de artikelen."
  else
    mv "$nu" "$vorige"
    commit_en_push
  fi
  [ $(( $(date +%s) + INTERVAL_MINUTEN * 60 )) -lt "$einde" ] || break
  sleep $(( INTERVAL_MINUTEN * 60 ))
done
# Alleen een nieuwe bouwtijd is geen reden voor een commit: anders gaf elke
# korte run een commit. Wel nog pushen wat eerder gecommit is maar niet weg kon.
if ! git fetch -q origin main || [ "$(git rev-list --count origin/main..HEAD)" != 0 ]; then
  commit_en_push
fi
rm -f "$vorige"
