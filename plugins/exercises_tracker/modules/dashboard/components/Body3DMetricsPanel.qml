pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import "." as LocalComp
import "../../../services/BodyMetricsEngine.js" as BodyMetrics

Flickable {
    id: body3dPanel
    property var hostRoot: null
    readonly property var root: hostRoot
    component PillButton: LocalComp.ExercisesPillButton { hostRoot: body3dPanel.hostRoot }

    objectName: "body3DMetricsPanel"
    visible: root.bodyGalleryMode === "body3d"
    Layout.fillWidth: true
    Layout.fillHeight: true
    Layout.minimumHeight: 180
    contentWidth: width
    contentHeight: body3dCol.implicitHeight + 8
    boundsBehavior: Flickable.StopAtBounds
    clip: true

    readonly property var profile: root.backend?.bodyProfile ?? ({ birthYear: 0, gender: "male", heightCm: 0, bmiStandard: "asian" })
    readonly property var snapshot: root.backend?.latestMeasurementSnapshot ?? ({})
    readonly property var metrics: root.backend?.latestBodyMetrics ?? ({})
    readonly property var trend: root.backend?.bodyTrendMatrix ?? ({ available: false })
    property string selectedZone: ""
    property bool profileEditorOpen: !(Number(profile?.heightCm ?? 0) > 0)
    property string profileInputError: ""

    function _severityColor(sev: string): color {
        if (sev === "good")
            return root.colAccent
        if (sev === "warn" || sev === "high")
            return root.colSecondaryMuscle
        if (sev === "critical")
            return root.colErrorText
        return root.colSubtext
    }

    function _fmtOpt(val, unitStr: string, dec = 1): string {
        if (val === null || val === undefined || !Number.isFinite(Number(val)))
            return "—"
        return Number(val).toFixed(dec) + (unitStr ? (" " + unitStr) : "")
    }

    ColumnLayout {
        id: body3dCol
        width: body3dPanel.width
        spacing: 8

        // Profile Setup Bar (Age / Birth Year, Gender, Height cm, BMI Standard)
        Rectangle {
            objectName: "body3dProfileBar"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            implicitHeight: profileBarCol.implicitHeight + 14
            radius: Appearance.rounding.small
            color: root.colCardElevated
            border.width: 0

            ColumnLayout {
                id: profileBarCol
                anchors.fill: parent
                anchors.margins: 7
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 6

                    MaterialSymbol {
                        text: "person"
                        iconSize: 16
                        color: root.colAccent
                    }

                    StyledText {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: {
                            const p = body3dPanel.profile
                            const g = p.gender === "female" ? Translation.tr("Female") : Translation.tr("Male")
                            const h = Number(p.heightCm) > 0 ? (Math.round(p.heightCm * 10) / 10 + " cm") : Translation.tr("Height unset")
                            const age = BodyMetrics.computeAge(p.birthYear, 0)
                            const ageTxt = age > 0 ? (age + "y") : Translation.tr("18+ adult")
                            const stdTxt = p.bmiStandard === "who" ? "WHO" : "Asian"
                            const w = Number(body3dPanel.snapshot.weightKg) > 0
                                ? (" · " + root.formatWeightDisplay(body3dPanel.snapshot.weightKg, 1))
                                : ""
                            return g + " · " + h + " · " + ageTxt + " · " + stdTxt + w
                        }
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        font.weight: Font.DemiBold
                        color: root.colText
                        elide: Text.ElideRight
                    }

                    PillButton {
                        objectName: "body3dToggleProfileButton"
                        implicitHeight: 26
                        toggled: body3dPanel.profileEditorOpen
                        iconName: "tune"
                        label: body3dPanel.profileEditorOpen ? Translation.tr("Done") : Translation.tr("Profile")
                        onClicked: body3dPanel.profileEditorOpen = !body3dPanel.profileEditorOpen
                    }
                }

                Flow {
                    visible: body3dPanel.profileEditorOpen
                    Layout.fillWidth: true
                    spacing: 6

                    PillButton {
                        implicitHeight: 28
                        toggled: body3dPanel.profile.gender === "male"
                        label: Translation.tr("Male")
                        onClicked: root.backend?.updateBodyProfile({ gender: "male" })
                    }

                    PillButton {
                        implicitHeight: 28
                        toggled: body3dPanel.profile.gender === "female"
                        label: Translation.tr("Female")
                        onClicked: root.backend?.updateBodyProfile({ gender: "female" })
                    }

                    PillButton {
                        implicitHeight: 28
                        toggled: body3dPanel.profile.bmiStandard !== "who"
                        label: Translation.tr("Asian BMI")
                        onClicked: root.backend?.updateBodyProfile({ bmiStandard: "asian" })
                        StyledToolTip { text: Translation.tr("Asia-Pacific IDI & WPRO (2000) BMI thresholds") }
                    }

                    PillButton {
                        implicitHeight: 28
                        toggled: body3dPanel.profile.bmiStandard === "who"
                        label: Translation.tr("WHO BMI")
                        onClicked: root.backend?.updateBodyProfile({ bmiStandard: "who" })
                        StyledToolTip { text: Translation.tr("International WHO BMI thresholds") }
                    }

                    Rectangle {
                        implicitHeight: 28
                        implicitWidth: 96
                        radius: 8
                        color: root.colInputBg
                        TextInput {
                            id: profileHeightField
                            objectName: "body3dHeightField"
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            verticalAlignment: TextInput.AlignVCenter
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: root.colText
                            text: Number(body3dPanel.profile.heightCm) > 0 ? String(body3dPanel.profile.heightCm) : ""
                            inputMethodHints: Qt.ImhFormattedNumbersOnly
                            function commitHeight(): void {
                                const raw = String(text ?? "").trim()
                                if (!raw.length) {
                                    body3dPanel.profileInputError = ""
                                    return
                                }
                                const h = Number(raw.replace(",", "."))
                                if (Number.isFinite(h) && h >= 50 && h <= 250) {
                                    body3dPanel.profileInputError = ""
                                    root.backend?.updateBodyProfile({ heightCm: h })
                                } else {
                                    body3dPanel.profileInputError = Translation.tr("Height must be between 50 and 250 cm")
                                }
                            }
                            onAccepted: commitHeight()
                            onEditingFinished: commitHeight()
                            StyledText {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                visible: !profileHeightField.text.length && !profileHeightField.activeFocus
                                text: Translation.tr("Height cm")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: root.colSubtext
                            }
                        }
                    }

                    Rectangle {
                        implicitHeight: 28
                        implicitWidth: 92
                        radius: 8
                        color: root.colInputBg
                        TextInput {
                            id: profileBirthYearField
                            objectName: "body3dBirthYearField"
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            verticalAlignment: TextInput.AlignVCenter
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: root.colText
                            text: Number(body3dPanel.profile.birthYear) > 0 ? String(body3dPanel.profile.birthYear) : ""
                            inputMethodHints: Qt.ImhDigitsOnly
                            function commitBirthYear(): void {
                                const raw = String(text ?? "").trim()
                                if (!raw.length) {
                                    body3dPanel.profileInputError = ""
                                    return
                                }
                                const maxYr = new Date().getFullYear()
                                const yr = Math.round(Number(raw))
                                if (/^\d+$/.test(raw) && Number.isFinite(yr) && yr >= 1900 && yr <= maxYr) {
                                    body3dPanel.profileInputError = ""
                                    root.backend?.updateBodyProfile({ birthYear: yr })
                                } else {
                                    body3dPanel.profileInputError = Translation.tr("Birth year must be between 1900 and %1").arg(maxYr)
                                }
                            }
                            onAccepted: commitBirthYear()
                            onEditingFinished: commitBirthYear()
                            StyledText {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                visible: !profileBirthYearField.text.length && !profileBirthYearField.activeFocus
                                text: Translation.tr("Birth year")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: root.colSubtext
                            }
                        }
                    }
                }

                StyledText {
                    objectName: "body3dProfileInputError"
                    visible: body3dPanel.profileEditorOpen && body3dPanel.profileInputError.length > 0
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    wrapMode: Text.WordWrap
                    text: body3dPanel.profileInputError
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: root.colErrorText
                }
            }
        }

        // Adult Exemption / Validation Error Banner (if < 18 or out-of-domain circumferences)
        Rectangle {
            objectName: "body3dValidationBanner"
            visible: Boolean(body3dPanel.metrics?.isAdultBlocked) || ((body3dPanel.metrics?.errors?.length ?? 0) > 0)
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            implicitHeight: valBannerCol.implicitHeight + 12
            radius: Appearance.rounding.small
            color: ColorUtils.mix(root.colErrorText, root.colCard, 0.84)

            ColumnLayout {
                id: valBannerCol
                anchors.fill: parent
                anchors.margins: 6
                spacing: 3

                Repeater {
                    model: body3dPanel.metrics?.errors ?? []
                    delegate: StyledText {
                        required property var modelData
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: "• " + String(modelData?.message || "")
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        font.weight: Font.Medium
                        color: root.colErrorText
                    }
                }
            }
        }

        // Interactive 3D Mannequin Stage with Circumference Rings
        Rectangle {
            objectName: "body3dStageCard"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            implicitHeight: stageCol.implicitHeight + 14
            radius: Appearance.rounding.small
            color: root.colCardElevated
            border.width: 0

            ColumnLayout {
                id: stageCol
                anchors.fill: parent
                anchors.margins: 7
                spacing: 6

                Rectangle {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    implicitHeight: Math.max(300, Math.min(440, Math.round(width * 0.9)))
                    radius: Appearance.rounding.small
                    color: root.colCard

                    LocalComp.BodyMannequin3DCanvas {
                        id: bodyMannequin3d
                        objectName: "body3dMannequinCanvas"
                        anchors.fill: parent
                        mode: "body"
                        gender: String(body3dPanel.profile.gender || "male")
                        showMeasurements: true
                        selectedZone: body3dPanel.selectedZone
                        measurements: ({
                            neckCm: Number(body3dPanel.snapshot.neckCm) || 0,
                            shouldersCm: Number(body3dPanel.snapshot.shouldersCm) || 0,
                            chestCm: Number(body3dPanel.snapshot.chestCm) || 0,
                            waistCm: Number(body3dPanel.snapshot.waistCm) || 0,
                            hipCm: Number(body3dPanel.snapshot.hipCm) || 0,
                            armCm: Number(body3dPanel.snapshot.armCm) || 0,
                            thighCm: Number(body3dPanel.snapshot.thighCm) || 0,
                            calfCm: Number(body3dPanel.snapshot.calfCm) || 0
                        })
                        surfaceColor: root.colCard
                        outlineColor: root.colSubtext
                        primaryColor: root.colErrorText
                        secondaryColor: root.colSecondaryMuscle
                        accentColor: root.colAccent
                        textColor: root.colText
                        labelBgColor: root.colCardElevated
                        onZoneClicked: zoneKey => {
                            body3dPanel.selectedZone = zoneKey
                            root.openMeasurementsForZone(zoneKey)
                        }
                    }

                    LocalComp.BodyOrbitControls {
                        target: bodyMannequin3d
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 8
                        surfaceColor: root.colCardElevated
                        iconColor: root.colText
                        hoverColor: root.colCardHover
                        accentColor: root.colAccent
                    }
                }
            }
        }

        // Composition KPIs (BMI, WHtR, Navy BFP, LBM, FFMI)
        Rectangle {
            objectName: "body3dMetricsCard"
            visible: !Boolean(body3dPanel.metrics?.isAdultBlocked)
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            implicitHeight: metricsCol.implicitHeight + 14
            radius: Appearance.rounding.small
            color: root.colCardElevated
            border.width: 0

            ColumnLayout {
                id: metricsCol
                anchors.fill: parent
                anchors.margins: 7
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 6

                    StyledText {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: Translation.tr("Body Composition (Estimated)")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.DemiBold
                        color: root.colText
                        elide: Text.ElideRight
                    }

                    Item {
                        Layout.preferredWidth: 20
                        Layout.preferredHeight: 20

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "info"
                            iconSize: 15
                            color: compInfoMouse.containsMouse ? root.colAccent : root.colSubtext
                        }

                        MouseArea {
                            id: compInfoMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.NoButton
                            StyledToolTip {
                                text: (body3dPanel.metrics?.waistGuide ?? BodyMetrics.waistMeasurementGuide(body3dPanel.profile.gender))
                                    + "\n\n" + BodyMetrics.ACSM_STATIC_GUIDE
                                    + "\n\n" + BodyMetrics.NAVY_UNCERTAINTY_NOTE + " " + BodyMetrics.ADULT_EXEMPTION_NOTE
                            }
                        }
                    }
                }

                GridLayout {
                    Layout.fillWidth: true
                    columns: body3dPanel.width < 340 ? 2 : 3
                    columnSpacing: 6
                    rowSpacing: 6

                    // BMI Tile
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 54
                        radius: 8
                        color: root.colCard
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 6
                            spacing: 1
                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                elide: Text.ElideRight
                                text: "BMI (" + (body3dPanel.profile.bmiStandard === "who" ? "WHO" : "Asian") + ")"
                                font.pixelSize: 10
                                color: root.colSubtext
                            }
                            StyledText {
                                objectName: "body3dBmiValue"
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                elide: Text.ElideRight
                                text: body3dPanel._fmtOpt(body3dPanel.metrics?.bmi, "", 1)
                                font.pixelSize: Appearance.font.pixelSize.normal
                                font.weight: Font.Bold
                                color: root.colText
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: body3dPanel.metrics?.bmiCategory?.label ?? Translation.tr("Need height + weight")
                                font.pixelSize: 10
                                color: body3dPanel._severityColor(body3dPanel.metrics?.bmiCategory?.severity ?? "")
                                elide: Text.ElideRight
                            }
                        }
                    }

                    // WHtR Tile
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 54
                        radius: 8
                        color: root.colCard
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 6
                            spacing: 1
                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                elide: Text.ElideRight
                                text: "WHtR"
                                font.pixelSize: 10
                                color: root.colSubtext
                            }
                            StyledText {
                                objectName: "body3dWhtrValue"
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                elide: Text.ElideRight
                                text: body3dPanel._fmtOpt(body3dPanel.metrics?.whtr, "", 2)
                                font.pixelSize: Appearance.font.pixelSize.normal
                                font.weight: Font.Bold
                                color: root.colText
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: body3dPanel.metrics?.whtrCategory?.label ?? Translation.tr("Need height + waist")
                                font.pixelSize: 10
                                color: body3dPanel._severityColor(body3dPanel.metrics?.whtrCategory?.severity ?? "")
                                elide: Text.ElideRight
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.NoButton
                            StyledToolTip { text: "WHtR (NICE)" }
                        }
                    }

                    // Body Fat (U.S. Navy BFP) Tile
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 54
                        radius: 8
                        color: root.colCard
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 6
                            spacing: 1
                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                elide: Text.ElideRight
                                text: Translation.tr("Body Fat")
                                font.pixelSize: 10
                                color: root.colSubtext
                            }
                            StyledText {
                                objectName: "body3dBfpValue"
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                elide: Text.ElideRight
                                text: body3dPanel._fmtOpt(body3dPanel.metrics?.bfp, "%", 1)
                                font.pixelSize: Appearance.font.pixelSize.normal
                                font.weight: Font.Bold
                                color: root.colText
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: body3dPanel.metrics?.bfpCategory?.label ?? (body3dPanel.profile.gender === "female" ? Translation.tr("Need waist + neck + hip") : Translation.tr("Need waist + neck"))
                                font.pixelSize: 10
                                color: body3dPanel._severityColor(body3dPanel.metrics?.bfpCategory?.severity ?? "")
                                elide: Text.ElideRight
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.NoButton
                            StyledToolTip { text: "U.S. Navy BFP" }
                        }
                    }

                    // LBM Tile
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 54
                        radius: 8
                        color: root.colCard
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 6
                            spacing: 1
                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                elide: Text.ElideRight
                                text: Translation.tr("Lean Mass")
                                font.pixelSize: 10
                                color: root.colSubtext
                            }
                            StyledText {
                                objectName: "body3dLbmValue"
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                elide: Text.ElideRight
                                text: body3dPanel.metrics?.lbmKg !== null && body3dPanel.metrics?.lbmKg !== undefined
                                    ? root.formatWeightDisplay(body3dPanel.metrics.lbmKg, 1)
                                    : "—"
                                font.pixelSize: Appearance.font.pixelSize.normal
                                font.weight: Font.Bold
                                color: root.colText
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: body3dPanel.metrics?.lbmKg !== null && body3dPanel.metrics?.lbmKg !== undefined
                                    ? Translation.tr("Fat-free mass est.")
                                    : Translation.tr("Requires valid BFP")
                                font.pixelSize: 10
                                color: root.colSubtext
                                elide: Text.ElideRight
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.NoButton
                            StyledToolTip { text: "Lean Mass (LBM)" }
                        }
                    }

                    // FFMI Tile
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.columnSpan: body3dPanel.width < 340 ? 2 : 2
                        implicitHeight: 54
                        radius: 8
                        color: root.colCard
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 6
                            spacing: 1
                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: "FFMI"
                                font.pixelSize: 10
                                color: root.colSubtext
                                elide: Text.ElideRight
                            }
                            StyledText {
                                objectName: "body3dFfmiValue"
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                elide: Text.ElideRight
                                text: body3dPanel._fmtOpt(body3dPanel.metrics?.ffmiDisplay, "", 1)
                                font.pixelSize: Appearance.font.pixelSize.normal
                                font.weight: Font.Bold
                                color: root.colText
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: body3dPanel.metrics?.ffmiCategory?.label ?? Translation.tr("Requires weight + BFP")
                                font.pixelSize: 10
                                color: body3dPanel._severityColor(body3dPanel.metrics?.ffmiCategory?.severity ?? "")
                                elide: Text.ElideRight
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.NoButton
                            StyledToolTip {
                                text: body3dPanel.profile.gender === "male"
                                    ? "FFMI (Normalized 1.80m · Kouri)"
                                    : "FFMI (Unnormalized · Schutz)"
                            }
                        }
                    }
                }
            }
        }

        // 9-State Weight vs Waist Trend Analysis Matrix
        Rectangle {
            objectName: "body3dTrendMatrixCard"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            implicitHeight: trendCol.implicitHeight + 14
            radius: Appearance.rounding.small
            color: root.colCardElevated
            border.width: 0

            ColumnLayout {
                id: trendCol
                anchors.fill: parent
                anchors.margins: 7
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    MaterialSymbol {
                        text: "insights"
                        iconSize: 15
                        color: body3dPanel.trend.available ? body3dPanel._severityColor(body3dPanel.trend.severity || "") : root.colSubtext
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: body3dPanel.trend.available
                            ? String(body3dPanel.trend.title || "")
                            : Translation.tr("9-State Recomposition Trend")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.DemiBold
                        color: root.colText
                        elide: Text.ElideRight
                    }

                    StyledText {
                        visible: body3dPanel.trend.available
                        text: {
                            const dw = Number(body3dPanel.trend.deltaWeightKg) || 0
                            const dwa = Number(body3dPanel.trend.deltaWaistCm) || 0
                            const dwDisp = root.kgToDisplayWeight(dw, 1)
                            return (dwDisp > 0 ? "+" : "") + dwDisp.toFixed(1) + " " + root.preferredWeightUnit
                                + " · " + (dwa > 0 ? "+" : "") + dwa.toFixed(1) + " cm"
                        }
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                        color: root.colAccent
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: body3dPanel.trend.available
                        ? String(body3dPanel.trend.interpretation || "")
                        : String(body3dPanel.trend.reason || Translation.tr("Log 2+ check-ins with weight & waist to compare."))
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: root.colSubtext
                }

                StyledText {
                    visible: body3dPanel.trend.available
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: String(body3dPanel.trend.intervalNote || "")
                    font.pixelSize: 10
                    color: body3dPanel.trend.recommendedIntervalMet ? root.colSubtext : root.colSecondaryMuscle
                }
            }
        }
    }
}
