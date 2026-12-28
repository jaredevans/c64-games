"""Python model of the talking-screen rules (the asm in talkrules.asm must agree with it)."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / 'tools'))
import make_dialogue  # noqa: E402
import make_place  # noqa: E402

_DATA = {}


def data(place='cinderhill'):
    """make_place.load() of a location"""
    if place not in _DATA:
        _DATA[place] = make_place.load(place)
    return _DATA[place]


class Talk:
    """One person's conversation state plus the squad's Known list (word ids) and the flags set."""

    def __init__(self, letter, known=None, flags=(), place='cinderhill', p=None, sick=()):
        d = p or data(place)
        self.p = d['people'][letter]
        self.keywords = d['keywords']
        self.sick = set(sick)
        self.extra = None               # the aside or hint somebody in the squad has ready
        self.asked = set()
        self.held = set()
        self.known = list(known) if known is not None else list(d['known_ids'])
        self.flags = set(flags)

    def met(self, need):
        return need.removeprefix('flag ') in self.flags if need.startswith('flag ') else self.keywords.index(need) in self.known

    def applies(self, after):
        """A version of a topic or greeting: without a condition, or with one of its two met."""
        return not after or any(map(self.met, after))

    def enter(self):
        return next(lines for after, lines in self.p['greets'] if self.applies(after))

    def holding_back(self):
        return bool(self.held)

    def open(self, topic):
        """Any one of the topic's needs is enough: a word on the Known list, or a flag."""
        return not topic['needs'] or any(map(self.met, topic['needs']))

    def offer(self, extra):
        self.extra = extra if extra and extra['member'] not in self.sick else None

    def learn(self, words):
        for i in map(self.keywords.index, words):
            if i not in self.known:
                self.known.append(i)

    def wants(self):
        """Who in the squad wants to speak"""
        return self.extra and self.extra['member']

    def press(self, member):
        """1-4: that member's lines, if it's them who wants to speak"""
        if self.wants() != member:
            return None
        said, self.extra = self.extra, None
        self.learn(said['reveals'])
        return said['lines']

    def ask(self, word):
        self.extra = None
        hits = [n for n in self.p['order'] if any(make_dialogue.matches(word, k) for k in self.p['topics'][n]['keys'])]
        for name in hits:
            t = self.p['topics'][name]
            if self.applies(t['after']):
                if not self.open(t):
                    self.held.add(name)
                    self.offer(t['hint'])
                    return t['else']
                self.held -= set(hits[hits.index(name):])      # and the versions behind it
                self.flags |= {t['set']} - {None}
                self.asked.add(name)
                self.learn(t['reveals'])
                self.offer(t['aside'])
                return t['say']
        return self.p['unknown']
