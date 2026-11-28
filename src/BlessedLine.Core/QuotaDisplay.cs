namespace BlessedLine.Core;

public enum QuotaDisplayState { Normal, Warning, Reached, Inactive }

public static class QuotaDisplay
{
    public static QuotaDisplayState GetState(Counter? counter, bool measuring, bool cutAtLimit)
    {
        if (counter is { LimitBytes: > 0 } limited && limited.UsedBytes >= limited.LimitBytes &&
            (cutAtLimit || measuring && limited.State == CounterState.Running))
            return QuotaDisplayState.Reached;
        if (!measuring || counter is null || counter.State == CounterState.Paused)
            return QuotaDisplayState.Inactive;
        if (counter is { LimitBytes: > 0, WarningBeforeBytes: > 0 } warned &&
            warned.UsedBytes >= warned.LimitBytes - warned.WarningBeforeBytes)
            return QuotaDisplayState.Warning;
        return QuotaDisplayState.Normal;
    }
}
