"""Synthetic phone-note probe. No device, user data, or cloud access."""
from encoder import PassageIndex
from evidence import fold
import re

# Oldest first. Keys are evaluation labels, never embedded.
notes = {
    'travel': 'The spare suitcase wheels are inside the blue toolbox.',
    'travel2': 'The blue suitcase is in the attic.',
    'office': 'El proyector de la oficina se guarda en el armario gris.',
    'office2': 'El control del proyector necesita dos pilas.',
    'old': 'We chose the harbor hotel for the project retreat.',
    'new': 'Change of plan for the project retreat. Book the hill lodge instead of the harbor hotel.',
    'backup': 'Backups run on Sundays because the studio is closed.',
    'backup2': 'Sunday studio bookings require advance payment.',
    'repair': 'La bicicleta roja queda lista el jueves en el taller.',
    'repair2': 'La bicicleta verde necesita una cadena nueva.',
    'decision': 'Use matte paper for the exhibition to prevent reflections.',
    'decision2': 'Exhibition prints are due on Monday.',
}
pairs = [
    ('travel', 'Find note about suitcase wheels', 'Busca nota sobre ruedas de maleta'),
    ('office', 'Find note about office projector storage', 'Busca nota sobre proyector oficina armario'),
    ('new', 'Find note about project retreat hotel', 'Busca nota sobre hotel del retiro del proyecto'),
    ('backup', 'Find note about Sunday backups', 'Busca nota sobre copias de seguridad del domingo'),
    ('repair', 'Find note about red bike pickup', 'Busca nota sobre bicicleta roja taller'),
    ('decision', 'Find note about matte paper', 'Busca nota sobre papel mate'),
    (None, 'Find note about suitcase wheel diameter', 'Busca nota sobre diámetro de ruedas de maleta'),
    (None, 'Find note about projector price', 'Busca nota sobre precio del proyector'),
    (None, 'Find note about retreat check-in time', 'Busca nota sobre hora de llegada al retiro'),
    (None, 'Find note about backup size', 'Busca nota sobre tamaño de las copias de seguridad'),
]
# Simulate the prefix matching for these explicit commands only.
ignored = set('note notes nota notas find search busca buscar about on my the a sobre mis mi de la el las los un una'.split())


def words(s):
    return re.findall(r'[^\W_]+', fold(s))


def prefix(q):
    terms = [w for w in words(q) if w not in ignored]
    return next((k for k in reversed(notes)
                 if all(any(v.startswith(t) for v in words(notes[k])) for t in terms)), None)


if __name__ == '__main__':
    index = PassageIndex(notes)
    print('language, method, first hits /6, unsupported returns /4')
    for lang, col in [('en', 1), ('es', 2)]:
        rows = []
        for row in pairs:
            target, q = row[0], row[col]
            raw = index.search(q, 1)[0][0]
            topic = q.split(' ', 3)[-1]  # fixed three-word command in these fixtures
            stripped = index.search(topic, 1)[0][0]
            rows.append((target, prefix(q), raw, stripped))
        for i, method in enumerate(('prefix', 'E5', 'topic'), 1):
            print(lang, method, sum(t[0] == t[i] for t in rows if t[0]),
                  sum(bool(t[i]) for t in rows if not t[0]))
            print('Misses:', [(t[0], t[i]) for t in rows if t[0] and t[0] != t[i]])
