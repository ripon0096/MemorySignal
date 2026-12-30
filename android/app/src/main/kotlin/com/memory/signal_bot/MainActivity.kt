package com.memory.signal_bot
import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import android.speech.tts.TextToSpeech
import java.util.Locale
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
class MainActivity: FlutterActivity() {
  private fun key(): SecretKey {
    val ks=KeyStore.getInstance("AndroidKeyStore"); ks.load(null)
    (ks.getEntry("memory_signal_key",null) as? KeyStore.SecretKeyEntry)?.let{return it.secretKey}
    val gen=KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES,"AndroidKeyStore")
    gen.init(KeyGenParameterSpec.Builder("memory_signal_key",KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
      .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
    return gen.generateKey()
  }
  override fun configureFlutterEngine(engine: FlutterEngine){
    super.configureFlutterEngine(engine)
    MethodChannel(engine.dartExecutor.binaryMessenger,"memory_signal/secure").setMethodCallHandler{call,result->
      try{
        val prefs=getSharedPreferences("secure_store",Context.MODE_PRIVATE)
        when(call.method){
          "write"->{ val k=call.argument<String>("key")!!; val v=call.argument<String>("value")!!
            val cipher=Cipher.getInstance("AES/GCM/NoPadding"); cipher.init(Cipher.ENCRYPT_MODE,key())
            val enc=cipher.doFinal(v.toByteArray(Charsets.UTF_8))
            prefs.edit().putString(k,Base64.encodeToString(cipher.iv,Base64.NO_WRAP)+":"+Base64.encodeToString(enc,Base64.NO_WRAP)).apply()
            result.success(true)}
          "read"->{ val k=call.argument<String>("key")!!; val raw=prefs.getString(k,null)
            if(raw==null){result.success(null)}else{
              val parts=raw.split(":"); val cipher=Cipher.getInstance("AES/GCM/NoPadding")
              cipher.init(Cipher.DECRYPT_MODE,key(),GCMParameterSpec(128,Base64.decode(parts[0],Base64.NO_WRAP)))
              result.success(String(cipher.doFinal(Base64.decode(parts[1],Base64.NO_WRAP)),Charsets.UTF_8))}}
          "delete"->{ val k=call.argument<String>("key")!!; prefs.edit().remove(k).apply(); result.success(true)}
          else->result.notImplemented()
        }
      }catch(e:Exception){result.error("SECURE",e.message,null)}
    }

    MethodChannel(engine.dartExecutor.binaryMessenger,"memory_signal/tts").setMethodCallHandler{call,result->
      try{
        when(call.method){
          "speak"->{ val text=call.argument<String>("text")?:""; val lang=call.argument<String>("lang")?:"en"
            initTts{ t->
              val loc=if(lang=="bn") Locale("bn","BD") else Locale.US
              val avail=t.isLanguageAvailable(loc)
              t.language=if(avail>=TextToSpeech.LANG_AVAILABLE) loc else Locale.US
              t.setSpeechRate(0.95f)
              val r=t.speak(text,TextToSpeech.QUEUE_FLUSH,null,"signal-voice")
              result.success(r==TextToSpeech.SUCCESS)
            } }
          "stop"->{ tts?.stop(); result.success(true) }
          "available"->{ initTts{ t-> result.success(t.isLanguageAvailable(Locale("bn","BD"))>=TextToSpeech.LANG_AVAILABLE) } }
          else->result.notImplemented()
        }
      }catch(e:Exception){result.error("TTS",e.message,null)}
    }
  }

  private var tts: TextToSpeech? = null
  private var ttsReady = false
  private val ttsQueue = mutableListOf<(TextToSpeech)->Unit>()
  private fun initTts(cb:(TextToSpeech)->Unit){
    val existing=tts
    if(existing!=null && ttsReady){ cb(existing); return }
    ttsQueue.add(cb)
    if(existing==null){
      tts=TextToSpeech(this){ status->
        ttsReady = status==TextToSpeech.SUCCESS
        val q=ttsQueue.toList(); ttsQueue.clear()
        val t=tts
        if(t!=null) q.forEach{ it(t) }
      }
    }
  }
  override fun onDestroy(){ tts?.stop(); tts?.shutdown(); super.onDestroy() }
}
