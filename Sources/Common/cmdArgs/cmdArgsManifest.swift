public enum CmdKind: String, CaseIterable, Equatable, Sendable {
    // Sorted

    case arrange
    case balanceSizes = "balance-sizes"
    case close
    case closeAllWindowsButCurrent = "close-all-windows-but-current"
    case config
    case debugWindows = "debug-windows"
    case desktop
    case dontArrange = "dont-arrange"
    case echo
    case enable
    case eval
    case execAndForget = "exec-and-forget"

    case _false = "false"

    case flattenWorkspaceTree = "flatten-workspace-tree"
    case floatAll = "float-all"
    case focus
    case focusBackAndForth = "focus-back-and-forth"
    case focusMonitor = "focus-monitor"
    case gotoView = "goto-view"
    case joinWith = "join-with"
    case layout
    case listApps = "list-apps"
    case listExecEnvVars = "list-exec-env-vars"
    case listModes = "list-modes"
    case listMonitors = "list-monitors"
    case listTree = "list-tree"
    case listWindows = "list-windows"
    case macosNativeFullscreen = "macos-native-fullscreen"
    case macosNativeMinimize = "macos-native-minimize"
    case mode
    case move = "move"
    case moveMouse = "move-mouse"
    case moveNodeToMonitor = "move-node-to-monitor"
    case reloadConfig = "reload-config"
    case resize
    case runCallback = "run-callback"
    case saveView = "save-view"
    case split
    case splitFinder = "split-finder"
    case subscribe
    case swap
    case test
    case testNot = "test-not"
    case triggerBinding = "trigger-binding"

    case _true = "true"

    case volume
    case zoomBack = "zoom-back"
    case zoomForward = "zoom-forward"
    case zoomIn = "zoom-in"
    case zoomOut = "zoom-out"
    case zoomReset = "zoom-reset"
    case zoomSibling = "zoom-sibling"
}

func initSubcommands() -> [String: any SubCommandParserProtocol] {
    var result: [String: any SubCommandParserProtocol] = [:]
    for kind in CmdKind.allCases {
        switch kind {
            case .arrange:
                result[kind.rawValue] = SubCommandParser(ArrangeCmdArgs.init)
            case .balanceSizes:
                result[kind.rawValue] = SubCommandParser(BalanceSizesCmdArgs.init)
            case .close:
                result[kind.rawValue] = SubCommandParser(CloseCmdArgs.init)
            case .closeAllWindowsButCurrent:
                result[kind.rawValue] = SubCommandParser(CloseAllWindowsButCurrentCmdArgs.init)
            case .config:
                result[kind.rawValue] = SubCommandParser(parseConfigCmdArgs)
            case .debugWindows:
                result[kind.rawValue] = SubCommandParser(DebugWindowsCmdArgs.init)
            case .desktop:
                result[kind.rawValue] = SubCommandParser(DesktopCmdArgs.init)
            case .dontArrange:
                result[kind.rawValue] = SubCommandParser(DontArrangeCmdArgs.init)
            case .echo:
                result[kind.rawValue] = SubCommandParser(EchoCmdArgs.init)
            case .enable:
                result[kind.rawValue] = SubCommandParser(parseEnableCmdArgs)
            case .eval:
                result[kind.rawValue] = SubCommandParser(EvalCmdArgs.init)
            case .execAndForget:
                break // exec-and-forget is parsed separately
            case ._false:
                result[kind.rawValue] = SubCommandParser(FalseCmdArgs.init)
            case .flattenWorkspaceTree:
                result[kind.rawValue] = SubCommandParser(FlattenWorkspaceTreeCmdArgs.init)
            case .floatAll:
                result[kind.rawValue] = SubCommandParser(FloatAllCmdArgs.init)
            case .focus:
                result[kind.rawValue] = SubCommandParser(parseFocusCmdArgs)
            case .focusBackAndForth:
                result[kind.rawValue] = SubCommandParser(FocusBackAndForthCmdArgs.init)
            case .focusMonitor:
                result[kind.rawValue] = SubCommandParser(parseFocusMonitorCmdArgs)
            case .gotoView:
                result[kind.rawValue] = SubCommandParser(GotoViewCmdArgs.init)
            case .joinWith:
                result[kind.rawValue] = SubCommandParser(JoinWithCmdArgs.init)
            case .layout:
                result[kind.rawValue] = SubCommandParser(parseLayoutCmdArgs)
            case .listApps:
                result[kind.rawValue] = SubCommandParser(parseListAppsCmdArgs)
            case .listExecEnvVars:
                result[kind.rawValue] = SubCommandParser(ListExecEnvVarsCmdArgs.init)
            case .listModes:
                result[kind.rawValue] = SubCommandParser(parseListModesCmdArgs)
            case .listMonitors:
                result[kind.rawValue] = SubCommandParser(parseListMonitorsCmdArgs)
            case .listTree:
                result[kind.rawValue] = SubCommandParser(ListTreeCmdArgs.init)
            case .listWindows:
                result[kind.rawValue] = SubCommandParser(parseListWindowsCmdArgs)
            case .macosNativeFullscreen:
                result[kind.rawValue] = SubCommandParser(parseMacosNativeFullscreenCmdArgs)
            case .macosNativeMinimize:
                result[kind.rawValue] = SubCommandParser(MacosNativeMinimizeCmdArgs.init)
            case .mode:
                result[kind.rawValue] = SubCommandParser(ModeCmdArgs.init)
            case .move:
                result[kind.rawValue] = SubCommandParser(parseMoveCmdArgs)
                // deprecated
                result["move-through"] = SubCommandParser(parseMoveCmdArgs)
            case .moveMouse:
                result[kind.rawValue] = SubCommandParser(parseMoveMouseCmdArgs)
            case .moveNodeToMonitor:
                result[kind.rawValue] = SubCommandParser(parseMoveNodeToMonitorCmdArgs)
            case .reloadConfig:
                result[kind.rawValue] = SubCommandParser(ReloadConfigCmdArgs.init)
            case .resize:
                result[kind.rawValue] = SubCommandParser(parseResizeCmdArgs)
            case .runCallback:
                result[kind.rawValue] = SubCommandParser(parseRunCallbackCmdArgs)
            case .saveView:
                result[kind.rawValue] = SubCommandParser(SaveViewCmdArgs.init)
            case .split:
                result[kind.rawValue] = SubCommandParser(parseSplitCmdArgs)
            case .splitFinder:
                result[kind.rawValue] = SubCommandParser(SplitFinderCmdArgs.init)
            case .subscribe:
                result[kind.rawValue] = SubCommandParser(parseSubscribeCmdArgs)
            case .swap:
                result[kind.rawValue] = SubCommandParser(parseSwapCmdArgs)
            case .test:
                result[kind.rawValue] = SubCommandParser(parseTestCmdArgs)
            case .testNot:
                result[kind.rawValue] = SubCommandParser(parseTestNotCmdArgs)
            case .triggerBinding:
                result[kind.rawValue] = SubCommandParser(parseTriggerBindingCmdArgs)
            case ._true:
                result[kind.rawValue] = SubCommandParser(TrueCmdArgs.init)
            case .volume:
                result[kind.rawValue] = SubCommandParser(VolumeCmdArgs.init)
            case .zoomBack:
                result[kind.rawValue] = SubCommandParser(ZoomBackCmdArgs.init)
            case .zoomForward:
                result[kind.rawValue] = SubCommandParser(ZoomForwardCmdArgs.init)
            case .zoomIn:
                result[kind.rawValue] = SubCommandParser(ZoomInCmdArgs.init)
            case .zoomOut:
                result[kind.rawValue] = SubCommandParser(ZoomOutCmdArgs.init)
            case .zoomReset:
                result[kind.rawValue] = SubCommandParser(ZoomResetCmdArgs.init)
            case .zoomSibling:
                result[kind.rawValue] = SubCommandParser(parseZoomSiblingCmdArgs)
        }
    }
    return result
}
