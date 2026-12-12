import json
C=json.load(open("classes.json"))
for c in C:
    print(f'### {c["name"]} ({len(c["methods"])} methods, data {c["data"]})')
    for m in c["methods"]:
        print(f'   {m["imp"]}  {m["sel"]:<60} {m["types"]}')
