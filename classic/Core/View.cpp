#include "View.h"

namespace immij {

std::vector<OnionSkin> OnionSkins(int frame, int frames, int before, int after) {
    std::vector<OnionSkin> out;
    before = before < 0 ? 0 : before > kOnionReach ? kOnionReach : before;
    after = after < 0 ? 0 : after > kOnionReach ? kOnionReach : after;
    for (int d = before > after ? before : after; d > 0; d--) {
        // Half strength for the nearest, a third for the next, and so on: 0.5 / d.
        int alpha = (128 + d / 2) / d;
        if (d <= before && frame - d >= 0) out.push_back({frame - d, {242, 64, 64}, alpha});
        if (d <= after && frame + d < frames) out.push_back({frame + d, {51, 115, 255}, alpha});
    }
    return out;
}

}  // namespace immij
