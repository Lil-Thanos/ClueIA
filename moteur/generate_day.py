"""Génère une journée d'habitants. Usage, depuis le dossier du projet : python moteur/generate_day.py [graine]"""
import json
import math
import random
import sys
from pathlib import Path

DATA = Path(__file__).resolve().parent.parent / "data"
START_HOUR = 6
DAY_MINUTES = 1440
CELLS_PER_MINUTE = 4
JITTER = 10  # variation des horaires, en minutes

# Nom, lieu à 6 h, puis « heure lieu » dans l'ordre de la journée.
ROUTINES = [
    ("Dexter", "maison_dunes", "7:30 cafe, 8:30 clinique, 12:30 plage, 13:30 clinique, 18:00 epicerie, 19:00 maison_dunes, 22:30 marais, 23:30 maison_dunes"),
    ("David", "maison_nord", "7:30 cafe, 8:15 commissariat, 12:00 place_centrale, 13:00 commissariat, 16:00 mairie, 17:30 commissariat, 19:30 maison_nord"),
    ("Maria", "maison_nord", "9:00 epicerie, 10:00 maison_nord, 14:00 parc, 15:30 salon_coiffure, 17:00 maison_nord"),
    ("William", "maison_ouest", "7:45 commissariat, 12:00 cafe, 13:00 commissariat, 15:00 parc, 16:00 commissariat, 20:00 bar, 23:00 maison_ouest"),
    ("Johny", "maison_est", "8:30 mairie, 12:15 cafe, 13:30 mairie, 18:30 eglise, 19:15 bar, 21:30 maison_est"),
    ("Apu", "maison_sud", "7:15 epicerie, 19:15 maison_sud"),
    ("Jack", "maison_port", "11:00 epicerie, 13:00 plage, 15:00 maison_port, 17:30 bar, 26:15 maison_port"),
    ("Père Noah", "eglise", "9:30 cimetiere, 10:30 eglise, 14:00 place_centrale, 15:00 eglise"),
    ("Rose", "maison_phare", "8:30 bibliotheque, 12:30 parc, 13:30 bibliotheque, 18:15 epicerie, 19:00 maison_phare"),
    ("Juliet", "maison_port", "8:45 salon_coiffure, 12:30 cafe, 13:30 salon_coiffure, 19:00 plage, 20:30 maison_port"),
    ("Ruby", "motel", "13:00 cafe, 15:00 place_centrale, 17:00 motel, 21:00 bar, 25:00 motel"),
    ("Raph", "entrepot", "6:30 maison_sud, 15:00 epicerie, 16:00 maison_sud, 19:30 entrepot"),
    ("Nora", "motel", "9:00 commissariat, 10:00 mairie, 11:30 cafe, 14:00 bibliotheque, 17:00 place_centrale, 20:00 bar, 23:30 motel"),
    ("Dr Simon", "maison_phare", "8:00 clinique, 13:00 cafe, 14:00 clinique, 18:30 parc, 19:30 maison_phare"),
    ("Léo", "motel", "7:00 mairie, 8:00 epicerie, 9:00 bibliotheque, 10:00 commissariat, 11:00 entrepot, 12:30 cafe, 14:00 plage, 16:00 motel"),
    ("Emma", "maison_ouest", "6:40 cafe, 15:00 salon_coiffure, 16:00 cafe, 23:00 maison_ouest"),
    ("Odette", "maison_sud", "8:30 eglise, 10:00 epicerie, 11:00 place_centrale, 12:00 maison_sud, 15:00 cimetiere, 16:30 parc, 18:00 maison_sud"),
]


def main() -> None:
    rng = random.Random(int(sys.argv[1]) if len(sys.argv) > 1 else 1)
    costs = json.loads((DATA / "map_graph.json").read_text(encoding="utf-8"))["travel_cost"]
    events = [{"t": 0, "type": "start", "version": 1, "start_time": f"{START_HOUR:02d}:00"}]
    later = []
    for number, (name, home, routine) in enumerate(ROUTINES, 1):
        who, place, free = f"p{number}", home, 0
        events.append({"t": 0, "type": "spawn", "who": who, "name": name, "location": home})
        for step in routine.split(", "):
            clock, to = step.split()
            hours, minutes = map(int, clock.split(":"))
            t = max(free, (hours - START_HOUR) * 60 + minutes + rng.randint(-JITTER, JITTER))
            free = t + math.ceil(costs[place][to] / CELLS_PER_MINUTE)
            if free > DAY_MINUTES:
                break
            later.append({"t": t, "type": "move", "who": who, "to": to, "arrive": free})
            place = to
    for hour in range(START_HOUR + 2, START_HOUR + 24, 3):
        kind = rng.choice(["clear", "clear", "cloudy", "rain", "fog"])
        later.append({"t": (hour - START_HOUR) * 60, "type": "weather", "kind": kind})
    events += sorted(later, key=lambda e: e["t"])
    text = "".join(json.dumps(e, ensure_ascii=False) + "\n" for e in events)
    (DATA / "events_example.jsonl").write_text(text, encoding="utf-8")
    print(f"{len(ROUTINES)} habitants, {len(later)} événements écrits.")


if __name__ == "__main__":
    main()
