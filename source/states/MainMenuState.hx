package states;
import flixel.FlxObject;
import flixel.addons.transition.FlxTransitionableState;
import flixel.addons.display.FlxBackdrop;
import flixel.effects.FlxFlicker;
import flixel.util.FlxAxes;
import backend.Highscore;
import backend.WeekData;
import states.editors.MasterEditorMenu;
import options.OptionsState;
class MainMenuState extends MusicBeatState
{
    public static var psychEngineVersion:String = '0.7.3'; // This is also used for Discord RPC
    public static var idiotsVersion:String = 'DEMO :)';
    public static var curSelected:Int = 0;
    var menuItems:FlxTypedGroup<FlxSprite>;
    var sideBar:FlxSprite;
    var optionShit:Array<String> = [
        'story_mode',
        'freeplay',
        'credits'
    ];
    var itemAssets:Array<String> = ['play', 'freeplay', 'credits'];
    var itemBaseX:Array<Float> = [];
    // Everything that isn't the background or a menu button; gets swept away on confirm
    var hudBits:Array<FlxSprite> = [];
    // Confirm animation state
    var itemGoFlyAway:FlxSprite;
    var flyBaseX:Float = 0;
    var flyBaseY:Float = 0;
    var shakeTime:Float = 0;
    var harlemShake:Bool = false;
    var flyingAway:Bool = false;
    inline static var bgScrollSpeed:Float = -1900;
    // Bottom dropdown menu
    var dropGroup:FlxSpriteGroup;
    var dropBar:FlxSprite;
    var dropItems:Array<FlxSprite> = [];
    var dropOptions:Array<String> = ['multiplayer', 'awards', 'options', 'gamejolt'];
    var dropOpen:Bool = false;
    var dropSelected:Int = 0;
    var dropClosedY:Float = 0;
    var dropOpenY:Float = 0;
    var dropTween:FlxTween;
    var dropHint:FlxText;
    var detailTitle:FlxText;
    var detailText:FlxText;
    var detailControls:FlxText;
    var bg:FlxBackdrop;
    var magenta:FlxBackdrop;
    var camFollow:FlxObject;
    override function create()
    {
        #if MODS_ALLOWED
        Mods.pushGlobalMods();
        #end
        Mods.loadTopMod();
        #if DISCORD_ALLOWED
        // Updating Discord Rich Presence
        DiscordClient.changePresence("In the Menus", null);
        #end
        transIn = FlxTransitionableState.defaultTransIn;
        transOut = FlxTransitionableState.defaultTransOut;
        persistentUpdate = persistentDraw = true;
        backend.GameJoltAPI.init();
        // Backdrops repeat sideways so the background can take off without showing its edges
        bg = new FlxBackdrop(Paths.image('menuBG'), X);
        bg.antialiasing = ClientPrefs.data.antialiasing;
        bg.scrollFactor.set(1, 1);
        bg.scale.set(1.175, 1.175);
        bg.updateHitbox();
        bg.screenCenter();
        add(bg);
        camFollow = new FlxObject(FlxG.width / 2, FlxG.height / 2, 1, 1);
        add(camFollow);
        magenta = new FlxBackdrop(Paths.image('menuDesat'), X);
        magenta.antialiasing = ClientPrefs.data.antialiasing;
        magenta.scrollFactor.set(1, 1);
        magenta.scale.set(1.175, 1.175);
        magenta.updateHitbox();
        magenta.screenCenter();
        magenta.visible = false;
        magenta.color = 0xFFfd719b;
        add(magenta);
        // SIDEBAR
        sideBar = new FlxSprite().loadGraphic(Paths.image('idiotsmenu/side menu'));
        sideBar.antialiasing = ClientPrefs.data.antialiasing;
        sideBar.setGraphicSize(0, FlxG.height + 10);
        sideBar.updateHitbox();
        sideBar.setPosition(0, -5);
        sideBar.scrollFactor.set();
        add(sideBar);
        hudBits.push(sideBar);

        var heading:FlxText = new FlxText(48, 34, 400, 'IDIOTS GALORE', 28);
        heading.setFormat(Paths.font('vcr.ttf'), 28, FlxColor.WHITE, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
        heading.scrollFactor.set();
        add(heading);
        hudBits.push(heading);
        var subheading:FlxText = new FlxText(50, 72, 400, 'MAIN MENU  /  ' + idiotsVersion, 15);
        subheading.setFormat(Paths.font('vcr.ttf'), 15, 0xFFFFE97F, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
        subheading.scrollFactor.set();
        add(subheading);
        hudBits.push(subheading);

        menuItems = new FlxTypedGroup<FlxSprite>();
        add(menuItems);
        for (i in 0...optionShit.length)
        {
            var menuItem:FlxSprite = new FlxSprite();
            menuItem.antialiasing = ClientPrefs.data.antialiasing;
            menuItem.frames = Paths.getSparrowAtlas('idiotsmenu/' + itemAssets[i]);
            menuItem.animation.addByPrefix('idle', itemAssets[i] + 'anim', 24, false);
            menuItem.animation.addByPrefix('selected', itemAssets[i] + 'select', 24, false);
            menuItem.animation.play('idle');
            menuItem.scale.set(0.56, 0.56);
            menuItem.updateHitbox();
            menuItem.setPosition(45, 145 + i * 135);
            menuItem.scrollFactor.set();
            itemBaseX.push(menuItem.x);
            menuItems.add(menuItem);
        }

        var panelX:Float = FlxG.width * 0.56;
        var panelY:Float = FlxG.height * 0.53;
        var panelWidth:Int = Std.int(FlxG.width * 0.39);
        var detailPanel:FlxSprite = new FlxSprite(panelX, panelY).makeGraphic(panelWidth, 142, FlxColor.BLACK);
        detailPanel.alpha = 0.78;
        detailPanel.scrollFactor.set();
        add(detailPanel);
        hudBits.push(detailPanel);
        var panelAccent:FlxSprite = new FlxSprite(panelX, panelY).makeGraphic(6, 142, 0xFFFFD35C);
        panelAccent.scrollFactor.set();
        add(panelAccent);
        hudBits.push(panelAccent);
        detailTitle = new FlxText(panelX + 22, panelY + 12, panelWidth - 44, '', 25);
        detailTitle.setFormat(Paths.font('vcr.ttf'), 25, 0xFFFFE97F, LEFT);
        detailTitle.scrollFactor.set();
        add(detailTitle);
        hudBits.push(detailTitle);
        detailText = new FlxText(panelX + 22, panelY + 50, panelWidth - 44, '', 16);
        detailText.setFormat(Paths.font('vcr.ttf'), 16, FlxColor.WHITE, LEFT);
        detailText.scrollFactor.set();
        add(detailText);
        hudBits.push(detailText);
        detailControls = new FlxText(panelX + 22, panelY + 110, panelWidth - 44, '', 12);
        detailControls.setFormat(Paths.font('vcr.ttf'), 12, 0xFFBBBBBB, LEFT);
        detailControls.scrollFactor.set();
        add(detailControls);
        hudBits.push(detailControls);

        // BOTTOM DROPDOWN
        dropGroup = new FlxSpriteGroup();
        dropGroup.scrollFactor.set();
        add(dropGroup);
        hudBits.push(dropGroup);
        dropBar = new FlxSprite().loadGraphic(Paths.image('idiotsmenu/dropdownalt'));
        dropBar.antialiasing = ClientPrefs.data.antialiasing;
        dropBar.scale.set(1.25, 1.25);
        dropBar.updateHitbox();
        dropGroup.add(dropBar);
        var tabH:Float = 38;
        #if MODS_ALLOWED
        if (hasCompletedWeekSam())
            dropOptions.push('terminal');
        #end
        for (i in 0...dropOptions.length)
        {
            var entry:FlxSprite;
            if(dropOptions[i] == 'options')
            {
                entry = new FlxSprite().loadGraphic(Paths.image('idiotsmenu/settings'));
                entry.antialiasing = ClientPrefs.data.antialiasing;
                entry.setGraphicSize(0, 55);
                entry.updateHitbox();
            }
            else if (dropOptions[i] == 'terminal')
            {
                entry = new FlxSprite().loadGraphic(Paths.image('idiotsmenu/terminal'));
                entry.antialiasing = ClientPrefs.data.antialiasing;
                entry.setGraphicSize(0, 42);
                entry.updateHitbox();
            }
            else
            {
                var label:String = switch (dropOptions[i])
                {
                    case 'multiplayer': 'MULTI';
                    case 'awards': 'AWARDS';
                    case 'gamejolt': 'GAMEJOLT';
                    default: '';
                };
                var fontSize:Int = 18;
                var txt:FlxText = new FlxText(0, 0, 0, label, fontSize);
                txt.setFormat(Paths.font("vcr.ttf"), fontSize, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
                entry = txt;
            }
            entry.x = dropBar.width * (i * 2 + 1) / (dropOptions.length * 2) - entry.width / 2;
            entry.y = tabH + ((dropBar.height - tabH) - entry.height) / 2;
            dropItems.push(entry);
            dropGroup.add(entry);
        }
        dropClosedY = FlxG.height - tabH;
        dropOpenY = FlxG.height - dropBar.height;
        dropGroup.setPosition(FlxG.width - dropBar.width - 25, dropClosedY);
        dropHint = new FlxText(FlxG.width - 190, FlxG.height - 29, 160, 'TAB / MORE', 14);
        dropHint.setFormat(Paths.font('vcr.ttf'), 14, FlxColor.WHITE, RIGHT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
        dropHint.scrollFactor.set();
        add(dropHint);
        hudBits.push(dropHint);
        var psychVer:FlxText = new FlxText(24, FlxG.height - 34, 0, "Psych Engine v" + psychEngineVersion, 12);
        psychVer.scrollFactor.set();
        psychVer.setFormat(Paths.font("vcr.ttf"), 12, FlxColor.WHITE, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
        add(psychVer);
        hudBits.push(psychVer);
        #if desktop
        var shortcuts:FlxText = new FlxText(24, FlxG.height - 59, 0, 'O / OST    G / GALLERY    M / MULTIPLAYER', 13);
        shortcuts.scrollFactor.set();
        shortcuts.setFormat(Paths.font('vcr.ttf'), 13, FlxColor.WHITE, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
        add(shortcuts);
        hudBits.push(shortcuts);
        #end
        changeItem();
        FlxG.mouse.visible = true;
        #if ACHIEVEMENTS_ALLOWED
        // Unlocks "Freaky on a Friday Night" achievement if it's a Friday and between 18:00 PM and 23:59 PM
        var leDate = Date.now();
        if (leDate.getDay() == 5 && leDate.getHours() >= 18)
            Achievements.unlock('friday_night_play');
        #if MODS_ALLOWED
        Achievements.reloadList();
        #end
        #end
        super.create();
        FlxG.camera.follow(camFollow, null, 9);
    }
    var selectedSomethin:Bool = false;
    override function update(elapsed:Float)
    {
        if (FlxG.sound.music.volume < 0.8)
        {
            FlxG.sound.music.volume += 0.5 * elapsed;
            if (FreeplayState.vocals != null)
                FreeplayState.vocals.volume += 0.5 * elapsed;
        }
        // Camera subtly follows the cursor
        camFollow.setPosition(
            FlxG.width / 2 + (FlxG.mouse.screenX - FlxG.width / 2) * 0.04,
            FlxG.height / 2 + (FlxG.mouse.screenY - FlxG.height / 2) * 0.04);
        updateitemGoFlyAway(elapsed);
        if (!selectedSomethin)
        {
            // Hover to select
            if (FlxG.mouse.justMoved)
            {
                if (!dropOpen)
                {
                    for (i in 0...menuItems.length)
                    {
                        if (i != curSelected && FlxG.mouse.overlaps(menuItems.members[i]))
                        {
                            selectItem(i);
                            break;
                        }
                    }
                }
                else
                {
                    for (i in 0...dropItems.length)
                    {
                        if (i != dropSelected && FlxG.mouse.overlaps(dropItems[i]))
                        {
                            selectDropItem(i);
                            break;
                        }
                    }
                }
            }
            if (!dropOpen)
            {
                if (controls.UI_UP_P)
                    changeItem(-1);
                if (controls.UI_DOWN_P)
                    changeItem(1);
                if (controls.BACK)
                {
                    selectedSomethin = true;
                    FlxG.sound.play(Paths.sound('cancelMenu'));
                    MusicBeatState.switchState(new TitleState());
                }
                if (controls.ACCEPT)
                    confirmSidebar();
            }
            else
            {
                if (controls.UI_LEFT_P)
                    changeDropItem(-1);
                if (controls.UI_RIGHT_P)
                    changeDropItem(1);
                if (controls.BACK)
                    toggleDropdown();
                if (controls.ACCEPT)
                    confirmDrop();
            }
            if (!selectedSomethin && FlxG.keys.justPressed.TAB)
                toggleDropdown();
            // MOUSE SUPPORT
            if (!selectedSomethin && FlxG.mouse.justPressed)
            {
                if (FlxG.mouse.overlaps(dropBar))
                {
                    var hitItem:Bool = false;
                    if (dropOpen)
                    {
                        for (i in 0...dropItems.length)
                        {
                            if (FlxG.mouse.overlaps(dropItems[i]))
                            {
                                selectDropItem(i);
                                confirmDrop();
                                hitItem = true;
                                break;
                            }
                        }
                    }
                    if (!hitItem) toggleDropdown();
                }
                else if (!dropOpen)
                {
                    for (i in 0...menuItems.length)
                    {
                        if (FlxG.mouse.overlaps(menuItems.members[i]))
                        {
                            selectItem(i);
                            confirmSidebar();
                            break;
                        }
                    }
                }
            }
            #if desktop
            if (!selectedSomethin && controls.justPressed('debug_1'))
            {
                selectedSomethin = true;
                MusicBeatState.switchState(new MasterEditorMenu());
            }
            if (!selectedSomethin && FlxG.keys.justPressed.M)
            {
                selectedSomethin = true;
                FlxG.sound.play(Paths.sound('confirmMenu'));
                MusicBeatState.switchState(new MultiplayerLobbyState());
            }
            if (FlxG.keys.justPressed.G)
            {
                selectedSomethin = true;
                MusicBeatState.switchState(new GalleryState());
            }
            if (FlxG.keys.justPressed.O)
            {
                selectedSomethin = true;
                MusicBeatState.switchState(new OstState());
            }
            #end
        }
        super.update(elapsed);
    }
    function confirmSidebar()
    {
        FlxG.sound.play(Paths.sound('confirmMenu'));
        selectedSomethin = true;
        if (ClientPrefs.data.flashing)
            FlxFlicker.flicker(magenta, 1.1, 0.15, false);

        // Background takes off sideways and keeps accelerating until we leave
        FlxTween.tween(bg.velocity, {x: bgScrollSpeed}, 1.4, {ease: FlxEase.quadIn});
        FlxTween.tween(magenta.velocity, {x: bgScrollSpeed}, 1.4, {ease: FlxEase.quadIn});

        // Everything else gets swept off screen
        for (bit in hudBits)
            FlxTween.tween(bit, {alpha: 0}, 0.4, {ease: FlxEase.quadOut});
        FlxTween.tween(sideBar, {x: -sideBar.width}, 0.5, {ease: FlxEase.quadIn});
        if (dropTween != null) dropTween.cancel();
        FlxTween.tween(dropGroup, {y: FlxG.height + 20}, 0.4, {ease: FlxEase.quadIn});
        for (i in 0...menuItems.members.length)
        {
            if (i == curSelected)
                continue;
            var other:FlxSprite = menuItems.members[i];
            FlxTween.cancelTweensOf(other, ['x']);
            FlxTween.tween(other, {alpha: 0, x: other.x - 220}, 0.4, {
                ease: FlxEase.quadIn,
                onComplete: function(twn:FlxTween)
                {
                    other.kill();
                }
            });
        }

        // The chosen button flies to the middle, hovers there harlemShake, then flies away
        var item:FlxSprite = menuItems.members[curSelected];
        FlxTween.cancelTweensOf(item);
        item.animation.play('selected', true);
        item.centerOffsets();
        item.alpha = 1;
        itemGoFlyAway = item;
        flyBaseX = (FlxG.width - item.width) * 0.5;
        flyBaseY = (FlxG.height - item.height) * 0.5;
        shakeTime = 0;
        FlxTween.tween(item, {x: flyBaseX, y: flyBaseY}, 0.55, {
            ease: FlxEase.quartOut,
            onComplete: function(twn:FlxTween)
            {
                harlemShake = true;
            }
        });

        new FlxTimer().start(1.15, function(tmr:FlxTimer)
        {
            harlemShake = false;
            flyingAway = true;
            item.setPosition(flyBaseX, flyBaseY);
            // backIn pulls the button back a touch before it rockets off the right side
            FlxTween.tween(item, {x: FlxG.width + item.width + 120}, 0.5, {
                ease: FlxEase.backIn,
                onComplete: function(twn:FlxTween)
                {
                    flyingAway = false;
                    itemGoFlyAway = null;
                    goToSelected();
                }
            });
        });
    }
    function updateitemGoFlyAway(elapsed:Float)
    {
        if (itemGoFlyAway == null) return;
        if (harlemShake)
        {
            shakeTime += elapsed;
            // Shake builds up the longer it hovers
            var amount:Float = 1.5 + shakeTime * 5;
            itemGoFlyAway.x = flyBaseX + FlxG.random.float(-amount, amount);
            itemGoFlyAway.y = flyBaseY + FlxG.random.float(-amount, amount);
        }
        else if (flyingAway)
            itemGoFlyAway.y = flyBaseY + FlxG.random.float(-2.5, 2.5);
    }
    function goToSelected()
    {
        switch (optionShit[curSelected])
        {
            case 'story_mode':
                MusicBeatState.switchState(new SectionSelectState(false));
            case 'freeplay':
                MusicBeatState.switchState(new SectionSelectState(true));
            case 'credits':
                MusicBeatState.switchState(new CreditsState());
        }
    }
    function toggleDropdown()
    {
        dropOpen = !dropOpen;
        FlxG.sound.play(Paths.sound('scrollMenu'));
        dropBar.loadGraphic(Paths.image(dropOpen ? 'idiotsmenu/dropdown' : 'idiotsmenu/dropdownalt'));
        dropBar.updateHitbox();
        if (dropTween != null) dropTween.cancel();
        dropTween = FlxTween.tween(dropGroup, {y: dropOpen ? dropOpenY : dropClosedY}, 0.35, {ease: FlxEase.quartOut});
        dropHint.text = dropOpen ? 'TAB / CLOSE' : 'TAB / MORE';
        if (dropOpen) changeDropItem(0);
        else updateDetails();
    }
    function changeDropItem(huh:Int)
    {
        selectDropItem(FlxMath.wrap(dropSelected + huh, 0, dropItems.length - 1));
    }
    function selectDropItem(index:Int)
    {
        if (index != dropSelected) FlxG.sound.play(Paths.sound('scrollMenu'));
        dropSelected = index;
        for (i in 0...dropItems.length)
            dropItems[i].color = (i == dropSelected) ? 0xFFFFE97F : FlxColor.WHITE;
        updateDetails();
    }
    function confirmDrop()
    {
        FlxG.sound.play(Paths.sound('confirmMenu'));
        selectedSomethin = true;
        switch (dropOptions[dropSelected])
        {
            case 'multiplayer':
                MusicBeatState.switchState(new MultiplayerLobbyState());
            case 'awards':
                #if ACHIEVEMENTS_ALLOWED
                MusicBeatState.switchState(new AchievementsMenuState());
                #else
                selectedSomethin = false;
                #end
            case 'options':
                MusicBeatState.switchState(new OptionsState());
                OptionsState.onPlayState = false;
                if (PlayState.SONG != null)
                {
                    PlayState.SONG.arrowSkin = null;
                    PlayState.SONG.splashSkin = null;
                    PlayState.stageUI = 'normal';
                }
            case 'gamejolt':
                MusicBeatState.switchState(new GameJoltState());
            #if MODS_ALLOWED
            case 'terminal':
                openTerminal();
            #end
        }
    }
    #if MODS_ALLOWED
    function hasCompletedWeekSam():Bool
    {
        WeekData.reloadWeekFiles(false);
        var week:WeekData = WeekData.weeksLoaded.get('weekSam');
        if (week == null || week.songs == null || week.songs.length == 0)
            return false;

        var songsSeen:Map<String, Bool> = new Map<String, Bool>();
        for (song in week.songs)
        {
            if (song == null || song.length < 1)
                return false;

            var songName:String = Paths.formatToSongPath(song[0]);
            if (songName.length == 0)
                return false;

            if (!songsSeen.exists(songName))
            {
                songsSeen.set(songName, true);
                var completed:Bool = Highscore.completedSongs.exists(songName);
                if (!completed)
                {
                    for (scoreKey in Highscore.songScores.keys())
                    {
                        if (Highscore.songScores.get(scoreKey) > 0
                            && (scoreKey == songName || StringTools.startsWith(scoreKey, songName + '-')))
                        {
                            completed = true;
                            break;
                        }
                    }
                }
                if (!completed)
                    return false;
            }
        }
        return songsSeen.keys().hasNext();
    }

    function openTerminal()
    {
        var transition:FlxSprite = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, FlxColor.BLACK);
        transition.scrollFactor.set();
        transition.alpha = 0;
        add(transition);
        FlxTween.tween(transition, {alpha: 1}, 0.35, {onComplete: function(tween:FlxTween)
        {
            persistentUpdate = false;
            if (FlxG.sound.music != null)
                FlxG.sound.music.stop();
            openSubState(new TerminalSubState(function(launchedSong:Bool)
            {
                persistentUpdate = true;
                if (!launchedSong)
                {
                    FlxG.mouse.visible = true;
                    FlxG.sound.playMusic(Paths.music('freakyMenu'));
                    FlxTween.tween(transition, {alpha: 0}, 0.35, {onComplete: function(tween:FlxTween)
                    {
                        remove(transition, true);
                        transition.destroy();
                        selectedSomethin = false;
                    }});
                }
            }));
        }});
    }
    #end
    function changeItem(huh:Int = 0)
    {
        if (curSelected >= menuItems.length) curSelected = 0;
        selectItem(FlxMath.wrap(curSelected + huh, 0, menuItems.length - 1));
    }
    function selectItem(index:Int)
    {
        FlxG.sound.play(Paths.sound('scrollMenu'));
        for (i in 0...menuItems.length)
        {
            var item:FlxSprite = menuItems.members[i];
            FlxTween.cancelTweensOf(item, ['x']);
            if (i == index)
            {
                item.animation.play('selected');
                item.centerOffsets();
                item.alpha = 1;
            }
            else
            {
                item.animation.play('idle');
                item.centerOffsets();
                item.alpha = 0.72;
            }
            FlxTween.tween(item, {x: itemBaseX[i] + (i == index ? 25 : 0)}, 0.18, {ease: FlxEase.quadOut});
        }
        curSelected = index;
        updateDetails();
    }

    function updateDetails()
    {
        var choice:String = dropOpen ? dropOptions[dropSelected] : optionShit[curSelected];
        switch (choice)
        {
            case 'story_mode':
                detailTitle.text = 'STORY MODE';
                detailText.text = 'Pick a section and play through its weeks.';
            case 'freeplay':
                detailTitle.text = 'FREEPLAY';
                detailText.text = 'Choose a section and play songs your way.';
            case 'credits':
                detailTitle.text = 'CREDITS';
                detailText.text = 'Meet the people behind the mod.';
            case 'multiplayer':
                detailTitle.text = 'MULTIPLAYER';
                detailText.text = 'Host or join a 1v1 match or live collaborative charting session.';
            case 'awards':
                detailTitle.text = 'AWARDS';
                detailText.text = 'Check out your achievements.';
            case 'options':
                detailTitle.text = 'OPTIONS';
                detailText.text = 'Adjust settings, manage data, and view replays.';
            case 'gamejolt':
                detailTitle.text = 'GAMEJOLT';
                detailText.text = 'Open the Game Jolt menu.';
            case 'terminal':
                detailTitle.text = 'TERMINAL';
                detailText.text = 'Open the command prompt.';
        }
        detailControls.text = dropOpen ? 'LEFT / RIGHT: SELECT    ACCEPT: OPEN    BACK: CLOSE' : 'UP / DOWN: SELECT    ACCEPT: OPEN    TAB: MORE';
    }
}
