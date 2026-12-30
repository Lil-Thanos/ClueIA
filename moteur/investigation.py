"""Deux jours : routines, crime hors champ, enquête. Usage : python moteur/investigation.py [graine]"""
import json
import math
import random
import sys
from collections import deque

from generate_day import CELLS_PER_MINUTE, DATA, JITTER, ROUTINES, START_HOUR

DAY = 1440
KILLER = "Dexter"
PROTECTED = {KILLER, "David", "William"}
SIGHT = 7  # distance, en cases, à laquelle un témoin reconnaît quelqu'un

ROWS = (DATA / "map_layout.txt").read_text(encoding="utf-8").split()
PLACES = {p["id"]: p for p in json.loads((DATA / "locations.json").read_text(encoding="utf-8"))["locations"]}


def path(a, b):
    """Plus court chemin sans diagonales (parcours en largeur)."""
    start, goal = tuple(PLACES[a]["entrances"][0]), tuple(PLACES[b]["entrances"][0])
    previous, queue = {start: None}, deque([start])
    while queue:
        x, y = cell = queue.popleft()
        if cell == goal:
            break
        for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if 0 <= ny < len(ROWS) and 0 <= nx < len(ROWS[0]) and ROWS[ny][nx] not in "#~T+" and (nx, ny) not in previous:
                previous[(nx, ny)] = cell
                queue.append((nx, ny))
    cells, cell = [], goal
    while cell is not None:
        cells.append(cell)
        cell = previous[cell]
    return cells[::-1]


def clock(t):
    minute = START_HOUR * 60 + t
    return f"{minute // 60 % 24:02d} h {minute % 60:02d}"


class Person:
    def __init__(self, number, name, home):
        self.id, self.name, self.home, self.moves = f"p{number}", name, home, []

    def place(self):
        return self.moves[-1]["to"] if self.moves else self.home

    def free(self):
        return self.moves[-1]["arrive"] if self.moves else 0

    def go(self, to, not_before):
        t = max(self.free(), not_before)
        arrive = t + math.ceil((len(path(self.place(), to)) - 1) / CELLS_PER_MINUTE)
        self.moves.append({"t": t, "type": "move", "who": self.id, "to": to, "arrive": arrive})
        return arrive

    def state(self, time):
        """(lieu ou None si en chemin, case occupée)."""
        here = self.home
        for move in self.moves:
            if time < move["t"]:
                break
            if time < move["arrive"]:
                cells = path(here, move["to"])
                ratio = (time - move["t"]) / (move["arrive"] - move["t"])
                return None, cells[int(ratio * (len(cells) - 1))]
            here = move["to"]
        return here, tuple(PLACES[here]["entrances"][0])


def follow(person, routine, day, rng, stop=10**9):
    for step in routine.split(", "):
        hour, to = step.split()
        h, m = map(int, hour.split(":"))
        t = day * DAY + (h - START_HOUR) * 60 + m + rng.randint(-JITTER, JITTER)
        if t >= stop:
            break
        person.go(to, t)


def find_opportunity(people, killer, rng):
    """Un habitant seul dans un lieu, le soir ou la nuit."""
    options = []
    for t in range(13 * 60, 22 * 60, 10):
        places = {p.name: p.state(t)[0] for p in people}
        for victim in people:
            where = places[victim.name]
            alone = [n for n, w in places.items() if w == where and n != KILLER] == [victim.name]
            if victim.name not in PROTECTED and where and alone and all(
                    victim.state(t + d)[0] == where for d in (20, 40, 60)):
                options.append((t, victim, where))
    return rng.choice(options)


def main():
    rng = random.Random(int(sys.argv[1]) if len(sys.argv) > 1 else 1)
    routines = {name: (home, steps) for name, home, steps in ROUTINES}
    people = [Person(i, name, home) for i, (name, home, _) in enumerate(ROUTINES, 1)]
    by_name = {p.name: p for p in people}
    for p in people:
        follow(p, routines[p.name][1], 0, rng)
    killer, david = by_name[KILLER], by_name["David"]

    start, victim, scene = find_opportunity(people, killer, rng)
    killer.moves = [m for m in killer.moves if m["arrive"] <= start]
    crime = killer.go(scene, start) + 5
    killer.go(killer.home, crime + 5)
    victim.moves = [m for m in victim.moves if m["t"] < crime]

    # Témoignages : uniquement ce que chacun pouvait voir autour de l'heure des faits.
    sightings, alibis = {}, set()
    for t in range(crime - 40, crime + 41, 2):
        states = {p.name: p.state(t) for p in people if p is not victim}
        for name, (where, cell) in states.items():
            for other, (there, cell2) in states.items():
                if other == name:
                    continue
                if where and where == there and abs(t - crime) <= 10:
                    alibis.add(other)
                elif there is None and math.dist(cell, cell2) <= SIGHT and name != KILLER:
                    near = math.dist(cell2, tuple(PLACES[scene]["entrances"][0])) <= 25
                    if near:
                        sightings.setdefault(name, (other, t))

    for p in people:
        if p is not victim:
            stop = DAY + 30 if p.name in ("David", "William") else 10**9
            follow(p, routines[p.name][1], 1, rng, stop)

    story = [{"t": crime, "type": "crime", "victim": victim.id, "location": scene}]
    found = DAY + 60
    story.append({"t": found, "type": "discover", "location": scene,
                  "text": f"{victim.name} est retrouvé(e) sans vie : {PLACES[scene]['name']}."})
    now = david.go(scene, found + 5) + 20
    by_name["William"].go(scene, found + 10)
    say = lambda t, who, text: story.append({"t": t, "type": "say", "who": who.id, "text": text})
    say(now, david, f"La mort remonte à environ {clock(crime - crime % 30)}.")

    # Indice matériel : qui, parmi les habitants, est passé par le marais ce jour-là ?
    marsh = {p.name for p in people if any(m["to"] == "marais" and m["t"] < DAY for m in p.moves)}
    say(now + 5, david, "Sur place : des traces de vase venant du marais.")

    witnesses = sorted(sightings) + [n for n in ("Maria", "Apu", "Père Noah") if n not in sightings and n != victim.name]
    scores = {}
    for name in [n for n in witnesses if n not in (KILLER, "David")][:6]:
        witness = by_name[name]
        arrival = david.go(witness.state(now + 40)[0] or witness.home, now + 10)
        now = arrival + 10
        if name in sightings:
            other, t = sightings[name]
            scores[other] = scores.get(other, 0) + 1
            say(now, witness, f"Vers {clock(t)}, j'ai croisé {other} dehors.")
        else:
            say(now, witness, "Je n'ai rien remarqué de particulier.")
    for p in people:
        if p is not victim and p.name != "David":
            scores[p.name] = scores.get(p.name, 0) + (p.name not in alibis) + 2 * (p.name in marsh)

    ranked = sorted(scores, key=scores.get, reverse=True)
    end = david.go("commissariat", now + 5) + 15
    if scores[ranked[0]] >= 3 and scores[ranked[0]] > scores[ranked[1]]:
        top = ranked[0]
        reasons = [text for ok, text in (
            (any(seen == top for seen, _ in sightings.values()), "vu dehors"),
            (top not in alibis, "sans alibi"), (top in marsh, "passé par le marais")) if ok]
        say(end, david, f"Tout désigne {top} ({', '.join(reasons)}). J'arrête ce suspect.")
    else:
        say(end, david, f"Pas de preuve suffisante. Je surveille {ranked[0]} et {ranked[1]}.")

    events = [{"t": 0, "type": "start", "version": 1, "start_time": f"{START_HOUR:02d}:00"}]
    events += [{"t": 0, "type": "spawn", "who": p.id, "name": p.name, "location": p.home} for p in people]
    later = story + [m for p in people for m in p.moves]
    later += [{"t": t, "type": "weather", "kind": rng.choice(["clear", "clear", "cloudy", "rain", "fog"])}
              for t in range(120, end, 180)]
    events += sorted(later, key=lambda e: e["t"])
    text = "".join(json.dumps(e, ensure_ascii=False) + "\n" for e in events)
    (DATA / "events_example.jsonl").write_text(text, encoding="utf-8")
    for e in story:
        print(clock(e["t"]), e.get("text", e["type"] + " " + e.get("location", "")))


if __name__ == "__main__":
    main()
