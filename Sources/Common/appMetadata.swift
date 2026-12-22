public let stableAeroSpaceAppId: String = "be.ichim.aerofractal"
#if DEBUG
    public let aeroSpaceAppId: String = "be.ichim.aerofractal.debug"
    public let aeroSpaceAppName: String = "AeroFractal-Debug"
#else
    public let aeroSpaceAppId: String = stableAeroSpaceAppId
    public let aeroSpaceAppName: String = "AeroFractal"
#endif
