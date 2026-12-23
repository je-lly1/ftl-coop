using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Windows.Forms;

namespace FtlCoop
{
    sealed class MigrationDialog : Form
    {
        readonly ComboBox list = new ComboBox();
        readonly List<Install> choices;
        readonly float scale;
        int S(int n) { return (int)Math.Round(scale * n); }
        internal Install Selected { get { return choices[list.SelectedIndex]; } }

        T Place<T>(T c,int x,int y,int w,int h) where T : Control
        {
            c.Bounds = new Rectangle(S(x),S(y),S(w),S(h));
            Controls.Add(c);
            return c;
        }

        Button Choice(string label,int x,int width,DialogResult result)
        {
            bool move = result == DialogResult.Yes;
            var button = new Button { Text=label, DialogResult=result, FlatStyle=FlatStyle.Flat,
                BackColor=move ? Color.FromArgb(95,228,199) : Color.FromArgb(29,46,65),
                ForeColor=move ? BackColor : ForeColor, Cursor=Cursors.Hand };
            button.FlatAppearance.BorderSize = 0;
            return Place(button,x,341,width,40);
        }

        // Keep the drive and the actual selected folder visible even for long
        // library paths. The final confirmation includes both complete paths.
        string FolderLabel(string path,int width)
        {
            var flags = TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix;
            if (TextRenderer.MeasureText(path,Font,Size.Empty,flags).Width <= S(width)) return path;
            int tail = Math.Min(96,path.Length - 4);
            while (tail > 1)
            {
                string shortPath = path.Substring(0,3) + "..." + path.Substring(path.Length - tail);
                if (TextRenderer.MeasureText(shortPath,Font,Size.Empty,flags).Width <= S(width)) return shortPath;
                tail--;
            }
            return path;
        }

        internal MigrationDialog(Install destination,List<Install> candidates,float factor)
        {
            choices = candidates;
            scale = factor;
            Text = "FTL Co-op Setup";
            StartPosition = FormStartPosition.CenterParent;
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MinimizeBox = MaximizeBox = false;
            AutoScaleMode = AutoScaleMode.None;
            Font = new Font("Segoe UI",14 * scale,GraphicsUnit.Pixel);
            BackColor = Color.FromArgb(15,25,39);
            ForeColor = Color.FromArgb(238,245,249);
            ClientSize = new Size(S(620),S(405));
            Place(new Label { Text="Move a separate copy to Steam?", Font=new Font("Segoe UI",21 * scale,FontStyle.Bold,GraphicsUnit.Pixel) },24,17,572,36);
            list.DropDownStyle = ComboBoxStyle.DropDownList;
            list.BackColor = Color.FromArgb(29,46,65);
            list.ForeColor = ForeColor;
            list.FlatStyle = FlatStyle.Flat;
            list.AccessibleName = "Separate installation";
            foreach (var c in choices) list.Items.Add(c.Name + "   " + c.InstalledVersion + "   " + FolderLabel(c.Target,286));
            Place(list,24,65,572,34);
            var location = Place(new Label { UseMnemonic=false, ForeColor=Color.FromArgb(95,228,199) },24,104,572,52);
            var text = Place(new Label { UseMnemonic=false },24,160,572,167);
            list.SelectedIndexChanged += (s,e) => {
                string same = Selected.SteamEdition == destination.SteamEdition
                    ? "Both copies use the same saves and profiles."
                    : "Setup copies saves and profiles to the new edition and stops if progress conflicts.";
                location.Text = "From " + FolderLabel(Selected.Target,514) + "\r\nTo " + destination.Name + " in " + FolderLabel(destination.Target,388);
                string keep = Directory.Exists(Path.Combine(Selected.Target,"game-2"))
                    ? "Only the first game moves. Choose Keep both to keep playing in two windows."
                    : "Choose Keep both to leave your separate copy and its shortcuts in place.";
                text.Text = same + "\r\n\r\nSetup copies preferences and checkpoints, then verifies the new installation before removing the old launcher, game files and matching shortcuts. It backs up your saves and any settings it replaces. Personal files stay in the old folder.\r\n\r\n" + keep;
            };
            list.SelectedIndex = 0;
            Choice("Migrate to Steam",24,214,DialogResult.Yes);
            Choice("Keep both",250,168,DialogResult.No);
            CancelButton = Choice("Cancel",430,166,DialogResult.Cancel);
            ActiveControl = (Button)CancelButton;
        }
    }
}
