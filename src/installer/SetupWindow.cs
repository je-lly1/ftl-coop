using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace FtlCoop
{
    sealed class SetupWindow : Form
    {
        static readonly Color Navy = Color.FromArgb(15,25,39), Paper = Color.FromArgb(238,245,249),
            Aqua = Color.FromArgb(95,228,199), Gray = Color.FromArgb(165,188,206), PanelColor = Color.FromArgb(29,46,65);
        readonly RadioButton steam = new RadioButton(), lan = new RadioButton();
        readonly TextBox game = new TextBox(), target = new TextBox();
        readonly CheckBox desktop = new CheckBox();
        readonly Button apply, remove, close, guide, licenses, recovery;
        readonly Label note, status;
        readonly ProgressBar progress;
        readonly float scale;
        bool busy;
        Install completed;

        [STAThread]
        static void Main()
        {
            using (var mutex = new Mutex(false, @"Local\FtlCoopSetup-156B10CA"))
            {
                try { if (!mutex.WaitOne(0)) { MessageBox.Show("FTL Co-op Setup is already open."); return; } }
                catch (AbandonedMutexException) { }
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                Application.Run(new SetupWindow());
            }
        }

        int S(int n) { return (int)Math.Round(scale * n); }
        T At<T>(T control, int x, int y, int w, int h, float px = 14, bool bold = false) where T : Control
        {
            control.Font = new Font("Segoe UI", px * scale, bold ? FontStyle.Bold : FontStyle.Regular, GraphicsUnit.Pixel);
            control.ForeColor = Paper;
            control.Bounds = new Rectangle(S(x), S(y), S(w), S(h));
            Controls.Add(control);
            return control;
        }
        Label Caption(string text, int x, int y, int w, int h, float px = 14, bool bold = false)
        {
            return At(new Label { Text = text, UseMnemonic = false }, x,y,w,h,px,bold);
        }
        Button ActionButton(string text, int x, int y, int w, Action action, int h = 34)
        {
            var b = At(new Button { Text = text, BackColor = PanelColor, FlatStyle = FlatStyle.Flat,
                Cursor = Cursors.Hand }, x,y,w,h,14,true);
            b.FlatAppearance.BorderSize = 0;
            b.Click += (sender,e) => action();
            return b;
        }
        void PathField(TextBox box, string label, int y)
        {
            Caption(label,30,y,600,21,14,true);
            At(box,30,y+25,488,30);
            box.AccessibleName = label;
            box.BackColor = PanelColor;
            box.BorderStyle = BorderStyle.FixedSingle;
            ActionButton("Browse...",530,y+21,104,() => {
                using (var d = new FolderBrowserDialog { Description = label, SelectedPath = box.Text,
                    ShowNewFolderButton = box == target })
                    if (d.ShowDialog(this) == DialogResult.OK) box.Text = d.SelectedPath;
            });
        }

        internal SetupWindow()
        {
            AutoScaleMode = AutoScaleMode.None;
            var area = Screen.PrimaryScreen.WorkingArea;
            using (var g = Graphics.FromHwnd(IntPtr.Zero))
                scale = Math.Min(g.DpiX / 96f, Math.Min((area.Height - 64) / 578f, (area.Width - 48) / 664f));
            Text = "FTL Co-op Setup   /   " + Dependency.Version;
            BackColor = Navy;
            StartPosition = FormStartPosition.CenterScreen;
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            ClientSize = new Size(S(664),S(578));
            DoubleBuffered = true;
            var header = At(new Panel(),0,0,664,94);
            header.Paint += DrawHeader;
            Caption("Choose an edition",30,111,600,26,18,true);
            At(steam,30,146,296,48,16,true);
            At(lan,338,146,296,48,16,true);
            steam.Text = "Steam friends";
            lan.Text = "LAN / Local";
            foreach (var r in new[] { steam, lan })
            {
                r.Appearance = Appearance.Button;
                r.FlatStyle = FlatStyle.Flat;
                r.FlatAppearance.BorderSize = 1;
                r.FlatAppearance.CheckedBackColor = Color.FromArgb(24,67,71);
                r.FlatAppearance.MouseOverBackColor = Color.FromArgb(36,75,83);
                r.TextAlign = ContentAlignment.MiddleCenter;
                r.Cursor = Cursors.Hand;
                r.CheckedChanged += (sender,e) => { if (((RadioButton)sender).Checked) SelectEdition(); };
            }
            note = Caption("",30,202,604,42);
            note.ForeColor = Gray;
            PathField(game,"Original FTL folder",249);
            PathField(target,"Install folder",314);
            At(desktop,30,382,300,26);
            desktop.Text = "Add a desktop shortcut";
            guide = ActionButton("Playtest guide",344,378,148,() => TextDialog("Playtest guide","PLAYTEST.txt"),32);
            licenses = ActionButton("Licenses",502,378,132,() => TextDialog("Licenses","LICENSE","THIRD-PARTY-NOTICES.md"),32);
            progress = At(new ProgressBar { Visible = false, Style = ProgressBarStyle.Marquee },30,419,604,5);
            status = Caption("",30,432,604,66);
            status.ForeColor = Gray;
            remove = ActionButton("Remove",30,509,120,() => Run(true),42);
            recovery = ActionButton("Setup files",162,509,145,ReviewFiles,42);
            close = ActionButton("Cancel",321,509,110,Close,42);
            apply = ActionButton("Install",443,509,191,() => Run(false),42);
            apply.BackColor = Aqua;
            apply.ForeColor = Navy;
            apply.FlatAppearance.MouseOverBackColor = Color.FromArgb(151,247,225);
            CancelButton = close;
            target.TextChanged += (sender,e) => RefreshAction();
            game.Text = GameLocation.FindFtl() ?? "";
            steam.Checked = true;
            FormClosing += (sender,e) => { if (busy) e.Cancel = true; };
        }

        void DrawHeader(object sender, PaintEventArgs e)
        {
            var g = e.Graphics;
            g.ScaleTransform(scale, scale);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            using (var bg = new LinearGradientBrush(new Rectangle(0,0,664,94),Color.FromArgb(27,49,68),Color.FromArgb(22,42,61),0f))
            using (var edge = new SolidBrush(Aqua))
            using (var white = new SolidBrush(Paper))
            using (var orbit = new Pen(Color.FromArgb(59,97,114),1.5f))
            using (var title = new Font("Segoe UI",27,FontStyle.Bold,GraphicsUnit.Pixel))
            using (var sub = new Font("Segoe UI",13,FontStyle.Bold,GraphicsUnit.Pixel))
            {
                g.FillRectangle(bg,0,0,664,94);
                g.DrawString("FTL Co-op Setup",title,white,26,13);
                g.DrawString("PUBLIC BETA    /    " + Dependency.Version,sub,edge,29,55);
                var stars = new Random(16);
                for (int i=0;i<55;i++) g.FillEllipse(white,stars.Next(335,662),stars.Next(2,91),1.3f,1.3f);
                for (int i=0;i<3;i++) g.DrawEllipse(orbit,435+i*19,-134+i*19,302-i*38,302-i*38);
                g.FillPolygon(edge,new[] {new Point(518,52),new Point(581,18),new Point(552,70),new Point(546,48)});
                g.FillPolygon(white,new[] {new Point(573,64),new Point(614,42),new Point(595,76),new Point(591,62)});
            }
        }

        void TextDialog(string title, params string[] names)
        {
            using (var form = new Form { Text = title, StartPosition = FormStartPosition.CenterParent,
                ClientSize = ClientSize, BackColor = Navy })
            {
                var box = new TextBox { ReadOnly = true, Multiline = true, ScrollBars = ScrollBars.Vertical,
                    Dock = DockStyle.Fill, BackColor = Navy, ForeColor = Paper, Font = note.Font };
                foreach (var name in names) box.AppendText(Encoding.UTF8.GetString(Install.Read(name))
                    .Replace("\r","").Replace("\n","\r\n") + "\r\n\r\n");
                box.Select(0,0);
                box.ScrollToCaret();
                form.Controls.Add(box);
                form.ShowDialog(this);
            }
        }

        void SelectEdition()
        {
            foreach (var r in new[] {steam,lan})
            {
                r.BackColor = PanelColor;
                r.ForeColor = r.FlatAppearance.BorderColor = r.Checked ? Aqua : Gray;
            }
            note.Text = steam.Checked ?
                "Online co-op with a Steam friend. Both players need Steam online and licensed copies of FTL. Includes LAN and two windows." :
                "Play on a trusted home network or in two windows. Requires the Steam version of FTL. No Steam multiplayer runtime is installed.";
            target.Text = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "Programs", Install.Edition(steam.Checked));
            RefreshAction();
        }

        void RefreshAction()
        {
            if (busy || completed != null) return;
            recovery.Visible = remove.Visible = false;
            apply.Enabled = true;
            status.ForeColor = Gray;
            try
            {
                var plan = new Install(steam.Checked,target.Text.Trim());
                string action = plan.State();
                apply.Text = action + (steam.Checked ? " Steam" : " LAN");
                recovery.Visible = remove.Visible = action == "Repair";
                status.Text = (action == "Install" || action == "Reinstall" ? "Setup creates a separate game copy. Allow 1 GB of space." :
                    action == "Update" ? "Earlier version found. Your settings, saves and backups will be kept." :
                    "Repair rebuilds the game from your Steam folder. Settings and saves stay in place.") +
                    "\r\nMissing dependencies require a verified download from GitHub (up to 20 MB).";
            }
            catch (Exception ex)
            {
                apply.Enabled = false;
                status.ForeColor = Color.LightSalmon;
                status.Text = ex.Message;
            }
        }

        void ReviewFiles()
        {
            try
            {
                var plan = new Install(steam.Checked,target.Text.Trim());
                string info = plan.RecoveryFiles(false);
                if (!info.Contains("(staging)")) { MessageBox.Show(this,info,Text); return; }
                if (MessageBox.Show(this,info + "\r\n\r\nRemove only verified files from abandoned staging folders? Rollback copies and modified files stay.",
                    Text,MessageBoxButtons.YesNo,MessageBoxIcon.Question,MessageBoxDefaultButton.Button2) == DialogResult.Yes)
                {
                    plan.RecoveryFiles(true);
                    MessageBox.Show(this,plan.RecoveryFiles(false),Text);
                }
            }
            catch (Exception ex) { MessageBox.Show(this,ex.Message,Text); }
        }

        void Shortcut(Install plan, Environment.SpecialFolder folder, bool uninstall)
        {
            string path = Path.Combine(Environment.GetFolderPath(folder), plan.Name + ".lnk");
            dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell"));
            dynamic link = shell.CreateShortcut(path);
            if (File.Exists(path))
            {
                if (!string.Equals((string)link.TargetPath, plan.Launcher, StringComparison.OrdinalIgnoreCase))
                    throw new IOException("Existing shortcut to another folder kept.");
                if (uninstall) File.Delete(path);
                return;
            }
            if (uninstall) return;
            link.TargetPath = plan.Launcher;
            link.WorkingDirectory = plan.Target;
            link.Save();
        }

        async void Run(bool uninstall)
        {
            if (busy) return;
            if (completed != null)
            {
                try
                {
                    completed.Open();
                    Close();
                }
                catch (Exception ex) { MessageBox.Show(this,ex.Message,Text); }
                return;
            }
            try
            {
                var plan = new Install(steam.Checked,target.Text.Trim());
                string mode = plan.State(), source = game.Text.Trim();
                Install.RequireClosed();
                if (uninstall && MessageBox.Show(this,
                    "Remove the managed files for " + plan.Name + " from\r\n" + plan.Target +
                    "?\r\n\r\nSaves, backups, changed files and preferences will stay.",Text,
                    MessageBoxButtons.YesNo,MessageBoxIcon.Question,MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
                if (!uninstall)
                {
                    Install.CheckSource(source,plan.Target);
                    if (!apply.Text.StartsWith(mode + " ", StringComparison.Ordinal) && apply.Text != "Reinstall")
                    {
                        RefreshAction();
                        MessageBox.Show(this,"The installation changed. Check the selected action and try again.",Text);
                        return;
                    }
                }
                busy = true;
                foreach (Control c in Controls) c.Enabled = false;
                status.Enabled = progress.Enabled = progress.Visible = true;
                Action<string> report = message => Invoke(new Action(() => status.Text = message + " ..."));
                Func<string,bool> consent = patch => (bool)Invoke(new Func<bool>(() => MessageBox.Show(this,
                    "Download missing dependencies from the FTL-Hyperspace projects on GitHub?\r\n\r\n" +
                    "Hyperspace 1.23.2 and " + patch + " (up to 20 MB). Setup verifies both files before use.\r\n\r\n" +
                    "For offline setup, place verified copies in\r\n" + Dependency.Cache,
                    Text,MessageBoxButtons.YesNo,MessageBoxIcon.Question) == DialogResult.Yes));
                await Task.Run(() => {
                    if (uninstall) plan.Remove();
                    else plan.Apply(source,Dependency.Cache,consent,mode,report);
                });
                Finish(plan,uninstall);
            }
            catch (OperationCanceledException) { status.Text = "Download cancelled. No installation files changed."; }
            catch (Exception ex)
            {
                status.ForeColor = Color.LightSalmon;
                status.Text = "Setup could not finish. Check the message and try again.";
                MessageBox.Show(this,ex.Message,Text,MessageBoxButtons.OK,MessageBoxIcon.Warning);
            }
            finally
            {
                if (busy)
                {
                    busy = progress.Visible = false;
                    if (completed == null) foreach (Control c in Controls) c.Enabled = true;
                    else guide.Enabled = licenses.Enabled = close.Enabled = apply.Enabled = true;
                }
            }
        }

        void Finish(Install plan, bool uninstall)
        {
            string extra = "";
            try
            {
                Shortcut(plan,Environment.SpecialFolder.Programs,uninstall);
                if (desktop.Checked || uninstall) Shortcut(plan,Environment.SpecialFolder.DesktopDirectory,uninstall);
            }
            catch (Exception ex) { extra = " Check shortcuts. " + ex.Message; }
            if (uninstall)
            {
                recovery.Visible = remove.Visible = false;
                status.Text = "Managed files removed. Saves and personal files were kept." + extra;
                apply.Text = "Reinstall";
                return;
            }
            completed = plan;
            recovery.Visible = remove.Visible = false;
            status.ForeColor = Aqua;
            status.Text = plan.Name + " is ready. Close setup or open the launcher below.\r\n" +
                (steam.Checked ? "Both players choose Steam. One hosts and the other selects their name." : "Host a game and send the private invite directly to your partner.") + extra;
            close.Text = "Finish";
            apply.Text = "Open launcher";
        }
    }
}
