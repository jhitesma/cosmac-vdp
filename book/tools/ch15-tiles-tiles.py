# tiles.py: cut a 16 x 16 picture into four 8 x 8 tiles of 4 bpp and
# print them as .db lines, in the order top left, top right, bottom
# left, bottom right. One character a pixel; KEY gives its value.
KEY = {'.': 0, 'k': 1, 'h': 2, 's': 3, 'r': 5, 'b': 6, 'o': 7, 'y': 8}
PIC = """
......kkkkk.....
.....khhhhhk....
.....kyyyyyk....
...kkkkkkkkkkk..
.....ksssskks...
.....kssssssk...
......ksssk.....
.....kkrrrrkk...
....krrrrrrrrk..
...ksrkrrrrkrsk.
...kskrrrrrrksk.
....kkbbbbbbkk..
.....kbbbkbbk...
.....kbbk.kbbk..
....kooook.koook
....kkkkk..kkkkk
""".split()

for n, (ty, tx) in enumerate([(0, 0), (0, 1), (1, 0), (1, 1)]):
    for y in range(8):
        v = [KEY[c] for c in PIC[ty * 8 + y][tx * 8:tx * 8 + 8]]
        row = ', '.join('0x%X%X' % (v[i], v[i + 1]) for i in range(0, 8, 2))
        print('        .db ' + row + (' ; tile %d' % (5 + n) if y == 0 else ''))
