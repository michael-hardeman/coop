with Sparrow;   use Sparrow;
with Coop_Chat; use Coop_Chat;

package Coop_Tools is

   MAX_RESULT : constant := 8_192;

   type Tool is (List_Units, List_Secrets, List_Sites, Read_Unit, Unit_Logs, Create_Unit, Write_Unit,
                 Start_Unit, Stop_Unit, Restart_Unit, Delete_Unit, Set_Site, Remove_Site, Show_Page, Animate,
                 Search_Images, List_Tags, Inspect_Image, Image_Docs);

   type Policy is (Automatic, Ask_First, Always_Ask);

   function  Name_Of      (Item : Tool) return Str;
   function  Policy_Of    (Item : Tool) return Policy;
   function  Description  (Item : Tool) return Str;
   function  Parameters   (Item : Tool) return Str;
   function  Request_Text (Item : Tool; Arguments : Str) return Str;
   function  Request_Body (Item : Tool; Arguments : Str) return Str;
   function  Busy_Text    (Item : Tool; Arguments : Str) return Str;
   function  Refusal      (Item : Tool; Arguments : Str) return Str;
   function  Scope_Of     (Item : Tool; Arguments : Str) return Str;
   function  Must_Ask     (Item : Tool; Arguments : Str) return Boolean;
   function  Reads_Outside_Text (Item : Tool) return Boolean;

   procedure Find    (Name : Str; Item : in out Tool; Found : in out Boolean);
   procedure Execute (Item      : Tool;
                      Arguments : Str;
                      Scratch   : Str;
                      Result    : in out Str_Unbound;
                      Events    : in out Event_List);

end;
