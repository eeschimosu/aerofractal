import Common

extension CmdArgs {
    func toCommand() -> ParsedCmd<any Command> {
        let command: any Command
        switch Self.info.kind {
            case ._false:
                command = FalseCommand(args: self as! FalseCmdArgs)
            case ._true:
                command = TrueCommand(args: self as! TrueCmdArgs)
            case .arrange:
                command = ArrangeCommand(args: self as! ArrangeCmdArgs)
            case .balanceSizes:
                command = BalanceSizesCommand(args: self as! BalanceSizesCmdArgs)
            case .close:
                command = CloseCommand(args: self as! CloseCmdArgs)
            case .closeAllWindowsButCurrent:
                command = CloseAllWindowsButCurrentCommand(args: self as! CloseAllWindowsButCurrentCmdArgs)
            case .config:
                command = ConfigCommand(args: self as! ConfigCmdArgs)
            case .debugWindows:
                command = DebugWindowsCommand(args: self as! DebugWindowsCmdArgs)
            case .desktop:
                command = DesktopCommand(args: self as! DesktopCmdArgs)
            case .dontArrange:
                command = DontArrangeCommand(args: self as! DontArrangeCmdArgs)
            case .echo:
                command = EchoCommand(args: self as! EchoCmdArgs)
            case .enable:
                command = EnableCommand(args: self as! EnableCmdArgs)
            case .eval:
                command = EvalCommand(args: self as! EvalCmdArgs)
            case .execAndForget:
                return .failure("exec-and-forget is not a real command and it's NOT allowed in the shell", EXIT_CODE_TWO)
            case .flattenWorkspaceTree:
                command = FlattenWorkspaceTreeCommand(args: self as! FlattenWorkspaceTreeCmdArgs)
            case .floatAll:
                command = FloatAllCommand(args: self as! FloatAllCmdArgs)
            case .focus:
                command = FocusCommand(args: self as! FocusCmdArgs)
            case .focusBackAndForth:
                command = FocusBackAndForthCommand(args: self as! FocusBackAndForthCmdArgs)
            case .focusMonitor:
                command = FocusMonitorCommand(args: self as! FocusMonitorCmdArgs)
            case .gotoView:
                command = GotoViewCommand(args: self as! GotoViewCmdArgs)
            case .joinWith:
                command = JoinWithCommand(args: self as! JoinWithCmdArgs)
            case .layout:
                command = LayoutCommand(args: self as! LayoutCmdArgs)
            case .listApps:
                command = ListAppsCommand(args: self as! ListAppsCmdArgs)
            case .listExecEnvVars:
                command = ListExecEnvVarsCommand(args: self as! ListExecEnvVarsCmdArgs)
            case .listModes:
                command = ListModesCommand(args: self as! ListModesCmdArgs)
            case .listMonitors:
                command = ListMonitorsCommand(args: self as! ListMonitorsCmdArgs)
            case .listTree:
                command = ListTreeCommand(args: self as! ListTreeCmdArgs)
            case .listWindows:
                command = ListWindowsCommand(args: self as! ListWindowsCmdArgs)
            case .macosNativeFullscreen:
                command = MacosNativeFullscreenCommand(args: self as! MacosNativeFullscreenCmdArgs)
            case .macosNativeMinimize:
                command = MacosNativeMinimizeCommand(args: self as! MacosNativeMinimizeCmdArgs)
            case .mode:
                command = ModeCommand(args: self as! ModeCmdArgs)
            case .move:
                command = MoveCommand(args: self as! MoveCmdArgs)
            case .moveMouse:
                command = MoveMouseCommand(args: self as! MoveMouseCmdArgs)
            case .moveNodeToMonitor:
                command = MoveNodeToMonitorCommand(args: self as! MoveNodeToMonitorCmdArgs)
            case .reloadConfig:
                command = ReloadConfigCommand(args: self as! ReloadConfigCmdArgs)
            case .resize:
                command = ResizeCommand(args: self as! ResizeCmdArgs)
            case .runCallback:
                command = RunCallbackCommand(args: self as! RunCallbackCmdArgs)
            case .saveView:
                command = SaveViewCommand(args: self as! SaveViewCmdArgs)
            case .split:
                command = SplitCommand(args: self as! SplitCmdArgs)
            case .splitFinder:
                command = SplitFinderCommand(args: self as! SplitFinderCmdArgs)
            case .subscribe:
                return .failure("subscribe is not supported in the eval", EXIT_CODE_TWO)
            case .swap:
                command = SwapCommand(args: self as! SwapCmdArgs)
            case .test:
                command = TestCommand(args: self as! TestCmdArgs)
            case .testNot:
                command = TestNotCommand(args: self as! TestNotCmdArgs)
            case .triggerBinding:
                command = TriggerBindingCommand(args: self as! TriggerBindingCmdArgs)
            case .volume:
                command = VolumeCommand(args: self as! VolumeCmdArgs)
            case .zoomBack:
                command = ZoomBackCommand(args: self as! ZoomBackCmdArgs)
            case .zoomForward:
                command = ZoomForwardCommand(args: self as! ZoomForwardCmdArgs)
            case .zoomIn:
                command = ZoomInCommand(args: self as! ZoomInCmdArgs)
            case .zoomOut:
                command = ZoomOutCommand(args: self as! ZoomOutCmdArgs)
            case .zoomReset:
                command = ZoomResetCommand(args: self as! ZoomResetCmdArgs)
            case .zoomSibling:
                command = ZoomSiblingCommand(args: self as! ZoomSiblingCmdArgs)
        }
        check(command.info == Self.info)
        return .cmd(command)
    }
}
