def split-percent [
    cells: int
    review: int
    source: int
    preferred: int
] {
    let minimum = (100 * $review / $cells) | math ceil

    # WezTerm rounds the target down and reserves one cell for the divider.
    let maximum = ((100 * ($cells - $source) / $cells) | math ceil) - 1

    [
        $maximum
        ([$minimum $preferred] | math max)
    ] | math min | into string
}

export def review-placement [owner: record, fullscreen: bool] {
    let cols = $owner.size?.cols? | default 0
    let rows = $owner.size?.rows? | default 0

    if $cols == 0 {
        return {direction: right, percent: '45', zoom: false}
    }

    let preferred = if $fullscreen { 67 } else { 60 }

    if $cols >= 182 and $rows >= 20 {
        {
            direction: right
            percent: (split-percent $cols 104 72 $preferred)
            zoom: false
        }
    } else if $rows >= 48 and $cols >= 104 {
        {
            direction: down
            percent: (split-percent $rows 28 18 $preferred)
            zoom: false
        }
    } else {
        {direction: down, percent: '60', zoom: true}
    }
}
