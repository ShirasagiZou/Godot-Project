using Godot;
using System;

public partial class BackRect : ColorRect
{
    [Export]
    private PackedScene numberScene;
    
	private Main main;
    // Called when the node enters the scene tree for the first time.
    public override void _Ready()
	{

    }

	// Called every frame. 'delta' is the elapsed time since the previous frame.
	public override void _Process(double delta)
	{
	}

    private Number CreateNumber()
    {
        var rd = GD.Randf();
        var number = numberScene.Instantiate<Number>();
        number.Position = Position;
        number.Value = rd > 0.2 ? 2 : 4;
        main.AddChild(number);
        return number;
    }
}
