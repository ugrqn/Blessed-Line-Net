using BlessedLine.Core;
using Xunit;

namespace BlessedLine.Core.Tests;

public sealed class UnusualUsageTests : IDisposable
{
    private const long MB = 1_000_000;
    private static readonly DateTimeOffset Now = new(2026, 12, 21, 23, 30, 0, TimeSpan.FromHours(3));
    private readonly DirectoryInfo _directory = Directory.CreateTempSubdirectory("blessed-unusual-");
    private readonly UsageHistory _history;

    public UnusualUsageTests() => _history = new(Path.Combine(_directory.FullName, "history.db"));
    public void Dispose() => _directory.Delete(recursive: true);

    private static UsagePoint Point(TimeSpan ago, string category, long down, long up = 0)
    {
        var time = Now - ago;
        return new(UsagePoint.LocalDay(time), time.ToUnixTimeSeconds() / 60, category, down, up, UsageQuality.Complete);
    }

    private static UsagePoint[] QuietDays(int days = 3) =>
        Enumerable.Range(1, days).Select(day => Point(TimeSpan.FromDays(day), "a:chrome", 10 * MB)).ToArray();

    [Fact]
    public void ReportsAnApplicationFarAboveItsBusiestHour()
    {
        _history.Write([.. QuietDays(), Point(TimeSpan.FromDays(2), "a:steam", 300 * MB),
            Point(TimeSpan.FromMinutes(50), "a:steam", 400 * MB, 5 * MB), Point(TimeSpan.FromMinutes(2), "a:steam", 400 * MB)], Now);
        Assert.Equal([new UnusualUsage("steam", 800 * MB, 5 * MB)], _history.Unusual(Now));
    }

    [Fact]
    public void AcceptsWhatTheApplicationHasDoneBefore()
    {
        // Two parts of the same earlier hour count together, also after they were rolled up.
        var earlier = new DateTimeOffset(2026, 12, 10, 20, 5, 0, TimeSpan.FromHours(3));
        _history.Write([.. QuietDays(), Point(Now - earlier, "a:steam", 250 * MB), Point(Now - earlier.AddMinutes(40), "a:steam", 250 * MB),
            Point(TimeSpan.FromMinutes(5), "a:steam", 900 * MB)], Now);
        Assert.Empty(_history.Unusual(Now));
    }

    [Fact]
    public void ForgetsHoursOlderThanTwoWeeks()
    {
        _history.Write([.. QuietDays(), Point(TimeSpan.FromDays(20), "a:steam", 5_000 * MB), Point(TimeSpan.FromMinutes(5), "a:steam", 900 * MB)], Now);
        Assert.Single(_history.Unusual(Now));
    }

    [Fact]
    public void CountsUploadsAndNewApplications()
    {
        _history.Write([.. QuietDays(), Point(TimeSpan.FromMinutes(5), "a:unknowntool", 0, 700 * MB)], Now);
        Assert.Equal([new UnusualUsage("unknowntool", 0, 700 * MB)], _history.Unusual(Now));
    }

    [Fact]
    public void IgnoresSmallOldAndUnnamedTraffic()
    {
        _history.Write([.. QuietDays(), Point(TimeSpan.FromMinutes(5), "a:small", 499 * MB), Point(TimeSpan.FromMinutes(61), "a:old", 900 * MB),
            Point(TimeSpan.FromMinutes(5), "a:(system)", 900 * MB), Point(TimeSpan.FromMinutes(5), "a:(unattributed)", 900 * MB),
            Point(TimeSpan.FromMinutes(5), "n:home", 900 * MB)], Now);
        Assert.Empty(_history.Unusual(Now));
    }

    [Fact]
    public void WaitsForThreeEarlierDaysOfHistory()
    {
        Assert.Empty(_history.Unusual(Now));
        _history.Write([.. QuietDays(2), Point(TimeSpan.FromMinutes(5), "a:steam", 900 * MB)], Now);
        Assert.Empty(_history.Unusual(Now));
        _history.Write([Point(TimeSpan.FromDays(3), "a:chrome", MB)], Now);
        Assert.Single(_history.Unusual(Now));
    }

    [Fact]
    public void ListsTheLargestFirst()
    {
        _history.Write([.. QuietDays(), Point(TimeSpan.FromMinutes(5), "a:one", 600 * MB), Point(TimeSpan.FromMinutes(5), "a:two", 900 * MB)], Now);
        Assert.Equal(["two", "one"], _history.Unusual(Now).Select(item => item.Application));
    }
}
