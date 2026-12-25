"""Rebuild the packaged, aggregate-only survey deck with Python 3."""
import csv
import json
from collections import Counter
from pathlib import Path
from urllib.request import urlretrieve

cache = Path("build/surveys")
cache.mkdir(parents=True, exist_ok=True)
deck = []
root = "https://raw.githubusercontent.com/fivethirtyeight/data/master/"


def load(path, skip=1):
    global source
    source = root + path + ".csv"
    file = cache / (Path(path).name + ".csv")
    if not file.exists():
        urlretrieve(source, file)
    with file.open(encoding="cp1252", newline="") as stream:
        rows = list(csv.reader(stream))
    return rows[0], rows[skip:]


def board(topic, question, counts, metric="selections", limit=6):
    top = sorted(counts.items(), key=lambda pair: -pair[1])[:limit]
    assert len(top) >= 3 and min(x[1] for x in top) > 0
    deck.append(dict(topic=topic, question=question, source=source,
                     metric=metric, answers=top))


def single(topic, question, index, labels=None):
    values = Counter(r[index] for r in rows if r[index] not in
                     ("", "-", "Other (please specify)", "I don't know"))
    if labels:
        assert len(values) == len(labels), values
        values = {labels[k]: v for k, v in values.items()}
    board(topic, question, values, "responses")


def checks(topic, question, indices, names):
    assert len(indices) == len(names)
    board(topic, question, {name: sum(bool(r[i]) for r in rows)
                            for i, name in zip(indices, names)})


header, rows = load("thanksgiving-2015/thanksgiving-2015-poll-data")
single("Holidays", "What takes center stage at Thanksgiving dinner?", 2)
single("Holidays", "How do people cook their Thanksgiving main dish?", 4)
single("Holidays", "What kind of cranberry sauce makes it to the table?", 8)
single("Holidays", "How far do people go for Thanksgiving?", 52, {
    "Thanksgiving is happening at my home--I won't travel at all": "Stay home",
    "Thanksgiving is local--it will take place in the town I live in": "In town",
    "Thanksgiving is out of town but not too far--it's a drive of a few hours or less": "A short drive",
    "Thanksgiving is out of town and far away--I have to drive several hours or fly": "Long drive or flight"})
single("Holidays", "What age limit did families set for the Thanksgiving kids’ table?", 54)
for start, end, food in [(11, 24, "side dish"), (26, 36, "kind of pie"),
                         (39, 48, "dessert besides pie")]:
    checks("Holidays", f"Name a popular Thanksgiving {food}.", range(start, end),
           [h.split(" - ")[-1] for h in header[start:end]])

header, rows = load("steak-survey/steak-risk-survey", 2)
single("Dinner", "How do steak eaters like their steak cooked?", 9)

header, rows = load("flying-etiquette-survey/flying-etiquette")
single("Flying", "How often do people recline their seat on a flight?", 2)
single("Flying", "Who gets the two armrests in a row of three seats?", 5, {
    "The arm rests should be shared": "Share them",
    "The person in the middle seat gets both arm rests": "Middle seat",
    "Whoever puts their arm on the arm rest first": "First come, first served",
    "The people in the aisle and window seats get both arm rests": "Aisle and window"})
single("Flying", "On a six-hour flight, how many times is it OK to get up from a window seat?", 10, {
    "Once": "Once", "Twice": "Twice", "Three times": "Three", "Four times": "Four",
    "It is not okay to get up during flight": "Never", "More than five times times": "Over five"})

header, rows = load("weather-check/weather-check")
single("Weather", "How do people usually get the weather forecast?", 2, {
    "The default weather app on your phone": "Built-in weather app",
    "Local TV News": "Local TV news", "The Weather Channel": "The Weather Channel",
    "Internet search": "Web search", "Newspaper": "Newspaper", "Radio weather": "Radio",
    "Newsletter": "Newsletter", "A specific website or app (please provide the answer)": "Specific app or website"})

header, rows = load("sleeping-alone-data/sleeping-alone-data", 2)
checks("Sleep", "Why might a couple sleep in different beds?", [9,10,11,13,14,15,16,17,18],
       ["Snoring","Bathroom trips","Illness","Room temperature","Argument",
        "Too little space","Sharing blankets","Child needs a parent","Different schedules"])
single("Sleep", "Where might someone sleep when a couple sleeps apart at home?", 5, {
    "Separate bedroom": "Another bedroom", "On the couch/chair": "Sofa or chair",
    "Shared bedroom, but one of us sleeps on the floor": "Bedroom floor",
    "Shared bedroom, different bed": "Second bed in same room",
    "I sleep in our shared bed, my partner is the one who sleeps somewhere else": "Usual bed"})

for region, end in [("MIDWEST",26), ("SOUTH",31)]:
    header, rows = load("region-survey/" + region)
    labels = rows.pop(0)
    checks("Geography", f"Which states did people put in the US {region.title()}?",
           range(6,end), labels[6:end])

header, rows = load("star-wars-survey/StarWars", 2)
films = ["The Phantom Menace","Attack of the Clones","Revenge of the Sith",
         "A New Hope","The Empire Strikes Back","Return of the Jedi"]
for rank, word in [("1","first"),("6","last")]:
    board("Movies", f"Which of the first six Star Wars films did viewers rank {word}?",
          {film:sum(r[i]==rank for r in rows) for i,film in enumerate(films,9)}, "rankings")
characters = ["Han Solo","Luke Skywalker","Leia","Anakin","Obi-Wan","Palpatine",
              "Darth Vader","Lando","Boba Fett","C-3PO","R2-D2","Jar Jar","Padmé","Yoda"]
for rating, word in [("Very favorably","positive"),("Very unfavorably","negative"),
                     ("Unfamiliar (N/A)","unfamiliar")]:
    board("Movies", f"Name a Star Wars character with lots of “{word}” ratings." if word=="unfamiliar"
          else f"Which Star Wars characters got the most strongly {word} votes?",
          {name:sum(r[i]==rating for r in rows) for i,name in enumerate(characters,15)}, "ratings")

header, rows = load("food-world-cup/food-world-cup-data")
countries = [h.split("cuisine of")[-1].strip(" .:�").removeprefix("the ") for h in header[3:43]]
for region, places in [("worldwide", countries), ("in Europe", "Belgium|Bosnia and Herzegovina|Croatia|England|France|Germany|Greece|Italy|Netherlands|Portugal|Spain|Switzerland|Ireland".split("|")),
                       ("in Asia","China|India|Japan|South Korea|Thailand|Vietnam|Iran".split("|")),
                       ("in South America","Argentina|Brazil|Chile|Colombia|Ecuador|Uruguay".split("|"))]:
    board("World food", f"Name a country {region} whose cuisine got lots of five-star votes.",
          {name:sum(r[countries.index(name)+3]=="5" for r in rows) for name in places},"five-star votes")

header, rows = load("candy-power-ranking/candy-data")
for i, kind in [(1,"a chocolate candy"),(2,"a fruity candy"),
                (3,"a caramel candy"),(4,"a peanut or almond candy"),
                (6,"a crispy rice or wafer candy"),(8,"a candy bar")]:
    board("Candy", f"Name {kind} that often won head-to-head votes.",
          {r[0]:round(float(r[-1]),4) for r in rows if (i==0 or r[i]=="1")
           and r[0] not in ("One dime","One quarter")}, "matchup win %")

source = "https://news.gallup.com/poll/16939/most-popular-season-coming-end.aspx"
board("Calendar", "Which seasons did Americans love most in 2005?",
      {"Spring":36,"Fall":27,"Summer":25,"Winter":11}, "Gallup 2005 US %")
board("Calendar", "Name a top-four favorite month in the US in 2005.",
      {"May":14,"October":13,"June":12,"December":12}, "Gallup 2005 US %")
board("Calendar", "Name a top-three favorite day of the week in the US in 2005.",
      {"Friday":29,"Saturday":25,"Sunday":23}, "Gallup 2005 US %")
source = "https://news.gallup.com/poll/4735/sports.aspx"
board("Sports", "Which sports did Americans most like watching in 2008?",
      {"Football":41,"Baseball":10,"Basketball":9,"Ice hockey":4,"Soccer":3,"Auto racing":3}, "Gallup 2008 US %")

# Keep the separately researched episode figures when rebuilding the CSV surveys.
for record in json.loads(Path("assets/deck.json").read_text(encoding="utf8")):
    if "gameshownewsnet.com/" in record["source"]:
        deck.append(record)

Path("assets/deck.json").write_text(json.dumps(deck, ensure_ascii=False, indent=2),encoding="utf8")
for b in deck:
    print(b["topic"], b["answers"][:3])
