using Ytiv.NativeMessaging;

using var pipe = new LocalPipe(LocalPipe.Name);
return await Frames.Relay(args, Console.OpenStandardInput(), Console.OpenStandardOutput(), pipe.Send);
