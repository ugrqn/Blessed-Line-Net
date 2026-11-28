using BlessedLine.Core;
using Xunit;

namespace BlessedLine.Core.Tests;

public sealed class QuotaDisplayTests
{
    [Theory]
    [InlineData(0, true, false, false, QuotaDisplayState.Normal)]
    [InlineData(900, true, false, false, QuotaDisplayState.Warning)]
    [InlineData(1000, true, false, false, QuotaDisplayState.Reached)]
    [InlineData(900, true, true, false, QuotaDisplayState.Inactive)]
    [InlineData(900, false, false, false, QuotaDisplayState.Inactive)]
    [InlineData(1000, false, false, true, QuotaDisplayState.Reached)]
    public void BadgeAndTaskbarUseCurrentMeasurementState(long used, bool measuring, bool paused, bool cut, QuotaDisplayState expected)
    {
        var counter = new Counter { UsedBytes = used, LimitBytes = 1000, WarningBeforeBytes = 100,
            State = paused ? CounterState.Paused : CounterState.Running };
        Assert.Equal(expected, QuotaDisplay.GetState(counter, measuring, cut));
    }
}
