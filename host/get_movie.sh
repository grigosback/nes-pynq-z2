#!/bin/sh
# Downloads the input recording of NICE PIPES by Jameson Hodge (no licence stated, so it is not in this repo).
# https://nice-pipes-rny88g.voyager.site/
cd "$(dirname "$0")/../movies" || exit 1
curl -fL -o nice-pipes.r08 https://nice-pipes-rny88g.voyager.site/_v/ff38acd5fc0947b0a9c728c2d616a553/inputs.bin &&
echo "3491a52f4fc7986cc96f597e24bc28cccae5fd8005ba8a230160cddd015b6eb6  nice-pipes.r08" | sha256sum -c
