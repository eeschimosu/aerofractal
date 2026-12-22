extension Workspace {
    @MainActor func normalizeContainers() {
        existingDesktop?.normalizeFloatGroups()
        rootTilingContainer.unbindEmptyAndAutoFlatten() // Beware! rootTilingContainer may change after this line of code
        if config.enableNormalizationOppositeOrientationForNestedContainers {
            rootTilingContainer.normalizeOppositeOrientationForNestedContainers()
        }
        validateCamera()
    }
}

extension TilingContainer {
    @MainActor fileprivate func unbindEmptyAndAutoFlatten() {
        if isRootContainer && layout == .tabs && children.count < 2 { layout = .tiles }
        // A tab group of one dissolves whatever the config says: the strip would hold a single tab (plan v0.5)
        let flattens = config.enableNormalizationFlattenContainers || layout == .tabs
        if let child = children.singleOrNil(), flattens && (child is TilingContainer || !isRootContainer) {
            if let workspace = nodeWorkspace, workspace.cameraRoot === self { workspace.setCamera(child) }
            child.unbindFromParent()
            let mru = parent?.mostRecentChild
            let previousBinding = unbindFromParent()
            child.bind(to: previousBinding.parent, adaptiveWeight: previousBinding.adaptiveWeight, index: previousBinding.index)
            (child as? TilingContainer)?.unbindEmptyAndAutoFlatten()
            if mru != self {
                mru?.markAsMostRecentChild()
            } else {
                child.markAsMostRecentChild()
            }
        } else {
            for child in children {
                (child as? TilingContainer)?.unbindEmptyAndAutoFlatten()
            }
            if children.isEmpty && !isRootContainer {
                if let workspace = nodeWorkspace, workspace.cameraRoot === self { workspace.setCamera(parent) }
                unbindFromParent()
            }
        }
    }
}
