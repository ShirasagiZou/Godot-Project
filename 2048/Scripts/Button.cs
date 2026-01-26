using Godot;
using System;

public partial class Button : Godot.Button
{
    private void Restart()
    {
        GetTree().ReloadCurrentScene();
    }
}
