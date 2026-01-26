using Godot;
using System;

public partial class ScoreLabel : Label
{
    private int score = 0;
    public int Score 
    { 
        get => score;
        set 
        {
            score = value;
            Text = $"Score: {score}";
        }
    }

    public void AddScore(int score)
    {
        Score += score;
    }
}
