// Compare whole phrases so that a shared word cannot win a different tile.
class AnswerMatcher {
  AnswerMatcher(Iterable<String> labels) {
    for (final label in labels) {
      final index = _choices.length;
      final choices = <String>{};
      for (final part in {label, ...label.split('/')}) {
        final key = _clean(part);
        choices.add(key);
        for (final other in _equivalents[key]?.split('|') ?? const <String>[]) {
          choices.add(_clean(other));
        }
      }
      choices.remove('');
      _choices.add(choices);
      for (final phrase in choices) {
        _exact.putIfAbsent(phrase, () => index);
        if (_exact[phrase] != index) _exact[phrase] = -1;
      }
    }
  }

  final _choices = <Set<String>>[];
  final _exact = <String, int>{};

  int find(String input) {
    final key = _clean(input);
    if (key.isEmpty) return -1;
    if (_exact.containsKey(key)) return _exact[key]!;
    // Short names, numbers and equally close answers need a human decision.
    final query = key.replaceAll(' ', '');
    if (query.length < 4 ||
        query.length > 60 ||
        RegExp(r'^\d+$').hasMatch(query)) return -1;
    var best = 3;
    var result = -1;
    for (var i = 0; i < _choices.length; i++) {
      for (final phrase in _choices[i]) {
        final target = phrase.replaceAll(' ', '');
        final size =
            target.length < query.length ? target.length : query.length;
        final limit = size >= 9 ? 2 : 1;
        if (size < 4 || (target.length - query.length).abs() > limit) continue;
        final distance = _distance(query, target);
        if (distance > limit || distance > best) continue;
        if (distance < best) {
          best = distance;
          result = i;
        } else if (result != i) {
          result = -1;
        }
      }
    }
    return result;
  }

  // Edit distance including a swap of adjacent letters.
  static int _distance(String a, String b) {
    var row = List.generate(b.length + 1, (j) => j);
    var previous = row;
    for (var i = 1; i <= a.length; i++) {
      final next = [i];
      for (var j = 1; j <= b.length; j++) {
        var cost = row[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1);
        if (row[j] + 1 < cost) cost = row[j] + 1;
        if (next.last + 1 < cost) cost = next.last + 1;
        if (i > 1 &&
            j > 1 &&
            a[i - 1] == b[j - 2] &&
            a[i - 2] == b[j - 1] &&
            previous[j - 2] + 1 < cost) {
          cost = previous[j - 2] + 1;
        }
        next.add(cost);
      }
      previous = row;
      row = next;
    }
    return row.last;
  }

  static String _clean(String input) {
    final text = input
        .toLowerCase()
        .replaceAll(RegExp('[éèêë]'), 'e')
        .replaceAll(RegExp('[áàâä]'), 'a')
        .replaceAll(RegExp('[íìîï]'), 'i')
        .replaceAll(RegExp('[óòôö]'), 'o')
        .replaceAll(RegExp('[úùûü]'), 'u')
        .replaceAll('ñ', 'n')
        .replaceAll(RegExp(r'[’\x27]'), '')
        .replaceAll(RegExp(r'[^a-z0-9\u00c0-\uffff]+'), ' ')
        .trim()
        .replaceFirst(
            RegExp(r'^(?:my guess is |i think |ill say |how about )'), '');
    return text
        .split(' ')
        .where((w) => !const {'a', 'an', 'the'}.contains(w))
        .map((w) {
      if (w.endsWith('oes') && w.length > 4) {
        return w.substring(0, w.length - 2);
      }
      if (w.length >= 4 &&
          w.endsWith('s') &&
          !w.endsWith('ss') &&
          !w.endsWith('us') &&
          !w.endsWith('as')) return w.substring(0, w.length - 1);
      return w;
    }).join(' ');
  }

  // Keys use the same normalized singular spelling as the answer labels.
  // Synonyms are candidates only when that particular answer is on the board.
  static const _equivalents = {
    'couch': 'sofa|loveseat',
    'sofa': 'couch|settee|loveseat',
    'sofa or chair': 'couch|sofa|chair|armchair|recliner|loveseat',
    'cane': 'walker|walking frame|walking stick',
    'food': 'chinese|chinese food|takeaway|take out|take out food|takeout|dinner',
    'car': 'automobile|vehicle|auto|my car|cars',
    'trash':
        'garbage|rubbish|waste|trash bags|garbage bags|take out the garbage',
    'money': 'cash|dollars|bank withdrawal|loan|bank loan',
    'dog': 'puppy|dogs|walking the dog|my dog|pet',
    'pet': 'cat|dog|pets|puppy|kitten',
    'air conditioner': 'ac|a c|air conditioning|ac unit|central air|aircon',
    'heater': 'heating system|central heating|furnace',
    'teeth': 'dentist|dental cleaning|teeth cleaning',
    'lawn mower': 'mower|lawnmower|grass cutter',
    'sleep': 'nap|napping|sleeping|take a nap|fall asleep',
    'snore': 'snoring',
    'pass gas': 'fart|farting|flatulence|passing gas|toot',
    'movie theater': 'cinema|movies|movie theatre|movie|theater',
    'built in weather app':
        'phone app|weather app|default app|phone weather app',
    'specific app or website': 'website|weather website|weather site',
    'usual bed': 'own bed|regular bed|my bed',
    'second bed in same room': 'another bed|other bed|second bed',
    '10 or younger': '10|ten|under 11',
    '21 or older': '21|twenty one|over 20',
    '12': 'twelve',
    '13': 'thirteen',
    '14': 'fourteen',
    '16': 'sixteen',
    'aisle and window': 'outside seats|window and aisle',
    'padme': 'padme amidala|queen amidala|amidala',
    'palpatine': 'emperor|emperor palpatine|darth sidious',
    'anakin': 'anakin skywalker',
    'snickers crisper': 'snickers crispy',
    'nestle crunch': 'crunch|crunch bar',
    'nestle butterfinger': 'butterfinger',
    'haribo gold bear': 'gummy bears|gummi bears|haribo',
    'peanut butter m m': 'peanut butter mms',
    'reese miniature': 'reeses minis|mini reeses',
    'milky way simply caramel': 'simply caramel',
    'reese piece': 'reeses pieces candy',
    'sweet potato casserole': 'sweet potatoes|sweet potato',
    'turducken': 'turkey duck chicken',
    'scratch': 'scratching|itch|itching',
    'drool': 'drooling|slobber|slobbering',
    'bathroom trip':
        'pee|poop|potty|bathroom|go to the bathroom|go to the toilet|use the restroom|use the bathroom',
    'whine': 'whining|complain|complaining',
    'balloon': 'party balloon|blowing up a balloon',
    'whistle': 'referee whistle|sports whistle',
    'horn':
        'instrument|trumpet|tuba|saxophone|flute|wind instrument|musical instrument|clarinet|trombone',
    'breathalyzer': 'breathalyser|breath test|alcohol test',
    'shrimp': 'prawn',
    'caviar': 'fish eggs|roe|fish roe',
    'lobster': 'lobster tail',
    'steak': 'filet mignon|ribeye|t bone',
    'construction': 'builder|construction worker|construction work',
    'athlete': 'sports player|professional athlete|football player',
    'trainer': 'personal trainer|gym teacher|physical education teacher|coach',
    'lumberjack': 'logger|woodcutter',
    'delivery': 'mail carrier|postman|postal worker|delivery driver|mailman',
    'gardener': 'gardening|landscaping|yard work',
    'beach': 'water|ocean|sea|shore|seashore|coast|seaside',
    'restaurant': 'seafood restaurant|crab shack',
    'grocery store': 'supermarket|fish market|grocery|seafood market',
    'pet store': 'pet shop|petstore',
    'picking up poop':
        'poop|poop scooping|dog poop|cleaning up poop|picking up dog poop|dog waste',
    'walking': 'walk|long walks|the walking',
    'big dog': 'large dog|huge dog',
    'low pay': 'money|pay|bad pay|poor wages|low wages|salary',
    'weather': 'rain|bad weather|climate|the heat|rainy days',
    'smell': 'odor|stink|bad smells',
    'church': 'synagogue|place of worship|temple|religious service',
    'work': 'meeting|office|at work|workplace|business meeting',
    'purse': 'handbag|pocketbook|wallet',
    'denture': 'false teeth|teeth',
    'family photo':
        'pictures|photos|family pictures|photo album|pictures of her family',
    'turkey': 'roast turkey|roasted turkey|turkey dinner|thanksgiving turkey',
    'ham': 'baked ham|honey baked ham',
    'roast beef': 'beef|pot roast',
    'baked': 'bake|baking|oven baked',
    'roasted': 'roast|roasting',
    'fried': 'fry|deep fry|deep fried|frying',
    'canned': 'can|from a can|store bought',
    'homemade': 'from scratch|home made|fresh',
    'none': 'nothing|no cranberry sauce',
    'stay home': 'home|at home|nowhere|stay at home',
    'in town': 'local|same town|nearby',
    'short drive': 'short trip|short car ride',
    'long drive or flight': 'fly|flying|airplane|plane|long drive|flight',
    'mashed potato': 'mash|potatoes|mashed spuds|potato mash',
    'roll': 'bread|bread rolls|dinner rolls',
    'green bean': 'string beans',
    'yam': 'sweet potatoes|candied yams',
    'corn': 'corn on the cob|sweetcorn',
    'pumpkin': 'pumpkin pie',
    'apple': 'apple pie',
    'pecan': 'pecan pie',
    'cherry': 'cherry pie',
    'sweet potato': 'sweet potato pie',
    'chocolate': 'chocolate pie',
    'ice cream': 'gelato|icecream',
    'well': 'well done|well cooked',
    'once in while': 'occasionally|sometimes|rarely|every now and then',
    'usually': 'often|most of the time',
    'never': 'zero|0|not once',
    'always': 'every time|all the time',
    'about half the time': 'half|half the time|50 percent',
    'middle seat': 'middle|center seat|middle person|person in the middle',
    'share them': 'share|everyone|both',
    'first come first served': 'whoever gets there first|first come',
    'three': '3|three times',
    'twice': '2|two|two times',
    'once': '1|one|one time',
    'four': '4|four times',
    'over five': 'more than five|six or more',
    'regular bed': 'own bed|my bed',
    'web search': 'google|internet search|search engine',
    'local tv news': 'local news|tv|television|tv news',
    'newspaper': 'paper',
    'weather channel': 'weather channel app',
    'snoring': 'snore|loud snoring',
    'illness': 'sick|sickness|being sick|health issues',
    'argument': 'fight|fighting|arguing|disagreement|had a fight',
    'different schedule':
        'different hours|work schedules|different shifts|shift work',
    'child needs parent': 'kids|child|baby|children|the baby',
    'another bedroom': 'spare room|guest room|guest bedroom|different room',
    'bedroom floor': 'floor|on the floor',
    'fall': 'autumn',
    'football': 'american football|nfl',
    'ice hockey': 'hockey|nhl',
    'auto racing': 'nascar|car racing|motor racing',
    'basketball': 'nba',
    'baseball': 'mlb',
    'united state': 'us|usa|america|american|united states of america',
    'italy': 'italian',
    'china': 'chinese',
    'mexico': 'mexican',
    'japan': 'japanese',
    'thailand': 'thai',
    'france': 'french',
    'india': 'indian',
    'south korea': 'korean|korea',
    'greece': 'greek',
    'germany': 'german',
    'spain': 'spanish',
    'ireland': 'irish',
    'brazil': 'brazilian',
    'argentina': 'argentinian|argentine',
    'vietnam': 'vietnamese',
    'chile': 'chilean',
    'colombia': 'colombian',
    'ecuador': 'ecuadorian',
    'uruguay': 'uruguayan',
    'empire strikes back': 'empire|empire strikes back|episode 5|episode v',
    'new hope': 'star wars|episode 4|episode iv',
    'return of jedi': 'jedi|episode 6|episode vi',
    'phantom menace': 'episode 1|episode i',
    'revenge of sith': 'episode 3|episode iii',
    'attack of clone': 'episode 2|episode ii',
    'han solo': 'han',
    'darth vader': 'vader',
    'jar jar': 'jar jar binks',
    'leia': 'princess leia|leia organa',
    'luke skywalker': 'luke',
    'obi wan': 'obi wan kenobi|kenobi',
    'r2 d2': 'artoo detoo|r2d2',
    'kit kat': 'kitkat',
    'reese peanut butter cup': 'peanut butter cups|reeses cups',
    '3 musketeer': 'three musketeers',
    '100 grand': 'hundred grand',
    'skittle original': 'skittles|original skittles',
  };
}
