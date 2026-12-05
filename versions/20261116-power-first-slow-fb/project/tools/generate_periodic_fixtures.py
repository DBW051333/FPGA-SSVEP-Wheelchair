"""Independent Python big-integer vectors for exact signed periodic products."""
from pathlib import Path
import random
root=Path(__file__).resolve().parents[1]
rng=random.Random(20261103)
xs=[-(1<<64),-(1<<64)+1,-(1<<63),-1,0,1,(1<<63)-1,(1<<64)-2,(1<<64)-1]
ys=[-(1<<31),-(1<<31)+1,-1,0,1,(1<<31)-1]
cases=[(x,y) for x in xs for y in ys]+[
    (rng.randrange(-(1<<64),1<<64),rng.randrange(-(1<<31),1<<31))
    for _ in range(700)]
target=root/'sim/fixtures/periodic_product.txt'
target.write_text(str(len(cases))+'\n'+''.join(
    f'{x&((1<<65)-1):017x} {y&((1<<32)-1):08x} {(x*y)&((1<<97)-1):025x}\n'
    for x,y in cases))
print('PERIODIC FIXTURES',len(cases))
