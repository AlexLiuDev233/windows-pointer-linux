#include "../kwin/repeated_scroll.h"

#include <gtest/gtest.h>

using namespace std::chrono_literals;
using KWin::WindowsPointer::RepeatedScroll;

TEST(RepeatedScroll, IncreasesOnlyAfterAStopAndCapsTheGain) {
    RepeatedScroll scroll;
    EXPECT_DOUBLE_EQ(scroll.apply(4.0, 0ms), 4.0);
    EXPECT_DOUBLE_EQ(scroll.apply(4.0, 10ms), 4.0);

    for (int repeat = 1; repeat <= 6; ++repeat) {
        const auto start = 100ms * repeat;
        EXPECT_DOUBLE_EQ(scroll.apply(0.0, start - 20ms), 0.0);
        const double expected = std::min(4.0 + repeat, 8.0);
        EXPECT_DOUBLE_EQ(scroll.apply(4.0, start), expected);
        EXPECT_DOUBLE_EQ(scroll.apply(4.0, start + 10ms), expected);
    }
}

TEST(RepeatedScroll, ResetsOnDirectionChangesAndAnExpiredGap) {
    RepeatedScroll scroll;
    EXPECT_DOUBLE_EQ(scroll.apply(-4.0, 0ms), -4.0);
    EXPECT_DOUBLE_EQ(scroll.apply(0.0, 10ms), 0.0);
    EXPECT_DOUBLE_EQ(scroll.apply(-4.0, 310ms), -5.0);
    EXPECT_DOUBLE_EQ(scroll.apply(4.0, 320ms), 4.0);
    EXPECT_DOUBLE_EQ(scroll.apply(0.0, 330ms), 0.0);
    EXPECT_DOUBLE_EQ(scroll.apply(0.0, 600ms), 0.0);
    EXPECT_DOUBLE_EQ(scroll.apply(4.0, 631ms), 4.0);
    EXPECT_DOUBLE_EQ(scroll.apply(0.0, 640ms), 0.0);
    EXPECT_DOUBLE_EQ(scroll.apply(-4.0, 650ms), -4.0);
}
