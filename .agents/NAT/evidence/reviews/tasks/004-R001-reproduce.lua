-- Client realm; send through middleware client eval after readiness.
Events.CallRemote("ClogsBridge:SubmitLog", Reliability.Reliable,
    { Text = "REVIEW_013_BAD_DEPS", Type = "Display", ClientTime = 1 },
    { rate_limit_allow = true })
